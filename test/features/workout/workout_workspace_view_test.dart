import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_frame.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_view.dart';

import 'workout_workspace_controller_test.dart' as harness;

class _DelayedStore extends harness.Store {
  Completer<void>? gate;
  @override
  Future<WorkoutPendingCommand?> load(String owner) async {
    final waiting = gate;
    gate = null;
    if (waiting != null) await waiting.future;
    return super.load(owner);
  }
}

final option = WorkoutCatalogOption(
  exerciseId: 'bench',
  displayName: 'Đẩy ngực',
  basisId: 'total',
  basisLabel: 'Tổng tải',
  catalogVersion: 'revision-1',
  mode: WorkoutLoadMode.externalTotal,
  allowedSides: {WorkoutSide.bilateral},
);

WorkoutNewSessionDefaults defaults() => WorkoutNewSessionDefaults(
  date: WorkoutDate.parse('2026-12-02'),
  timezoneIana: 'Asia/Ho_Chi_Minh',
);

Widget view(
  harness.Rig rig, {
  WorkoutNewSessionDefaults Function()? resolve,
  Future<WorkoutNewSessionDefaults> Function()? fresh,
  Object? scope,
  bool saveAvailable = true,
  bool openExercises = false,
}) => ProviderScope(
  child: MaterialApp(
    theme: NouraTheme.light,
    home: Scaffold(
      body: WorkoutWorkspaceView(
        controller: rig.workspace,
        openExercises: openExercises,
        saveAvailable: saveAvailable,
        catalog: [option],
        exerciseLabels: const {},
        newSessionDefaults: resolve ?? defaults,
        resolveNewSessionDefaults: fresh,
        creationScope: scope,
        chooseDate: (_) async => WorkoutDate.parse('2026-12-03'),
      ),
    ),
  ),
);

Future<void> tap(WidgetTester tester, Key key) async {
  await tester.pump();
  final target = find.byKey(key);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    '8027 browse exercises from Add without creating a draft until confirmed',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await tester.pumpWidget(view(rig, openExercises: true));
      await tester.pumpAndSettle();
      expect(find.byKey(WorkoutSessionEditorPanel.searchKey), findsOneWidget);
      expect(rig.workspace.state.editor.draft, isNull);
      await tap(tester, WorkoutSessionEditorPanel.catalogOptionKey(option));
      expect(rig.workspace.state.editor.draft, isNull);
      await tap(tester, WorkoutSessionEditorPanel.addExerciseButtonKey);
      expect(rig.workspace.state.editor.draft?.exercises.length, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the visible save notice follows the same availability as the editor',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await tester.pumpWidget(view(rig, saveAvailable: false));
      expect(find.textContaining('Chưa thể lưu buổi tập.'), findsOneWidget);
      expect(find.textContaining('Bản thử nghiệm có hỗ trợ lưu'), findsNothing);
      await tester.pumpWidget(view(rig));
      expect(find.textContaining('Chưa thể lưu buổi tập.'), findsNothing);
      expect(find.textContaining('Bản thử nghiệm có hỗ trợ lưu'), findsNothing);
      expect(rig.workspace.state.editor.draft, isNull);
    },
  );

  testWidgets(
    'fresh async defaults override cached values; failed read never falls back',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      final gate = Completer<WorkoutNewSessionDefaults>();
      var calls = 0;
      await tester.pumpWidget(
        view(
          rig,
          resolve: () => throw StateError('cached fallback forbidden'),
          fresh: () {
            calls++;
            return gate.future;
          },
        ),
      );
      final button = find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey);
      await tester.tap(button);
      await tester.tap(button);
      await tester.pump();
      expect(calls, 1);
      expect(rig.workspace.state.editor.draft, isNull);
      gate.complete(
        WorkoutNewSessionDefaults(
          date: WorkoutDate.parse('2026-12-03'),
          timezoneIana: 'Asia/Tokyo',
        ),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.draft!.timezoneIana, 'Asia/Tokyo');
      expect(rig.workspace.state.editor.draft!.date.value, '2026-12-03');
      rig.workspace.discardEditorChanges();
      await tester.pumpWidget(
        view(rig, fresh: () async => throw StateError('PRIVATE_READ_ERROR')),
      );
      await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
      expect(rig.workspace.state.editor.draft, isNull);
      expect(find.byKey(WorkoutWorkspaceView.creationErrorKey), findsOneWidget);
      expect(find.textContaining('PRIVATE_READ_ERROR'), findsNothing);
    },
  );

  testWidgets('async preference reply after A to B cannot create a B session', (
    tester,
  ) async {
    final rig = harness.Rig();
    addTearDown(rig.workspace.dispose);
    await rig.workspace.bindAuth(harness.auth('A'), harness.a);
    final gate = Completer<WorkoutNewSessionDefaults>();
    await tester.pumpWidget(view(rig, fresh: () => gate.future));
    await tester.tap(find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey));
    await tester.pump();
    await rig.workspace.bindAuth(harness.auth('B'), harness.b);
    gate.complete(defaults());
    await tester.pumpAndSettle();
    expect(rig.workspace.state.editor.draft, isNull);
    expect(find.byKey(WorkoutWorkspaceView.creatingKey), findsNothing);
    expect(find.byKey(WorkoutWorkspaceView.creationErrorKey), findsNothing);
  });

  testWidgets(
    'changing creation dependency invalidates pending defaults without resetting workspace',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      final gate = Completer<WorkoutNewSessionDefaults>();
      await tester.pumpWidget(
        view(rig, scope: Object(), fresh: () => gate.future),
      );
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey));
      await tester.pump();
      await tester.pumpWidget(
        view(rig, scope: Object(), fresh: () async => defaults()),
      );
      gate.complete(
        WorkoutNewSessionDefaults(
          date: WorkoutDate.parse('2026-12-03'),
          timezoneIana: 'Asia/Tokyo',
        ),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.draft, isNull);
      await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
      expect(
        rig.workspace.state.editor.draft!.timezoneIana,
        'Asia/Ho_Chi_Minh',
      );
    },
  );

  testWidgets(
    'creates only on click using fresh host date and zone; composes editor/date chooser',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      var calls = 0;
      await tester.pumpWidget(
        view(
          rig,
          resolve: () {
            calls++;
            return defaults();
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(rig.workspace.state.editor.draft, isNull);
      await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
      expect(calls, 1);
      expect(rig.workspace.state.editor.draft!.date.value, '2026-12-02');
      expect(
        rig.workspace.state.editor.draft!.timezoneIana,
        'Asia/Ho_Chi_Minh',
      );
      expect(find.byType(WorkoutSessionEditorPanel), findsOneWidget);
      await tap(tester, WorkoutSessionEditorPanel.dateButtonKey);
      expect(rig.workspace.state.editor.draft!.date.value, '2026-12-03');
      await tester.enterText(
        find.byKey(WorkoutSessionEditorPanel.titleFieldKey),
        'Buổi thân trên',
      );
      await tester.pump();
      expect(rig.workspace.state.editor.draft!.title, 'Buổi thân trên');
      expect(rig.gateway.previews, 0);
    },
  );

  testWidgets('frame blocks new-session replacement of unsaved buffer', (
    tester,
  ) async {
    final rig = harness.Rig();
    addTearDown(rig.workspace.dispose);
    await rig.workspace.bindAuth(harness.auth('A'), harness.a);
    var calls = 0;
    await tester.pumpWidget(
      view(
        rig,
        resolve: () {
          calls++;
          return defaults();
        },
      ),
    );
    await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
    final draft = rig.workspace.state.editor.draft;
    await tester.ensureVisible(
      find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey),
    );
    await tester.tap(find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(identical(draft, rig.workspace.state.editor.draft), isTrue);
    expect(find.byKey(WorkoutWorkspaceFrame.unsavedNoticeKey), findsOneWidget);
  });

  testWidgets(
    'creation coalesces double tap and drops stale result after logout',
    (tester) async {
      final store = _DelayedStore();
      final rig = harness.Rig(store: store);
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      var calls = 0;
      await tester.pumpWidget(
        view(
          rig,
          resolve: () {
            calls++;
            return defaults();
          },
        ),
      );
      final gate = Completer<void>();
      store.gate = gate;
      final button = find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.tap(button);
      await tester.pump();
      expect(calls, 1);
      expect(find.byKey(WorkoutWorkspaceView.creatingKey), findsOneWidget);
      final binding = rig.workspace.bindAuth(harness.auth('B'), harness.b);
      gate.complete();
      await binding;
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.draft, isNull);
      expect(find.byKey(WorkoutWorkspaceView.creatingKey), findsNothing);
      expect(find.byKey(WorkoutWorkspaceView.creationErrorKey), findsNothing);
      await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
      expect(calls, 2);
      expect(rig.workspace.state.editor.draft, isNotNull);
    },
  );

  testWidgets(
    'host errors are redacted and retry works; masked owner clears error',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      var fail = true;
      await tester.pumpWidget(
        view(
          rig,
          resolve: () {
            if (fail) throw StateError('SECRET_HOST_TOKEN');
            return defaults();
          },
        ),
      );
      await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
      expect(find.byKey(WorkoutWorkspaceView.creationErrorKey), findsOneWidget);
      expect(find.textContaining('SECRET_HOST_TOKEN'), findsNothing);
      await rig.workspace.bindAuth(
        const AuthSessionState(status: AuthStatus.signedOut),
        null,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(WorkoutWorkspaceView.creationErrorKey), findsNothing);
      await rig.workspace.bindAuth(harness.auth('B'), harness.b);
      fail = false;
      await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
      expect(rig.workspace.state.editor.draft, isNotNull);
    },
  );

  testWidgets('synchronous host context mutation invalidates original click', (
    tester,
  ) async {
    final rig = harness.Rig();
    addTearDown(rig.workspace.dispose);
    await rig.workspace.bindAuth(harness.auth('A'), harness.a);
    await tester.pumpWidget(
      view(
        rig,
        resolve: () {
          unawaited(
            rig.workspace.bindAuth(
              const AuthSessionState(status: AuthStatus.signedOut),
              null,
            ),
          );
          return defaults();
        },
      ),
    );
    await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
    expect(rig.workspace.state.editor.draft, isNull);
    expect(find.byKey(WorkoutWorkspaceFrame.lockedKey), findsOneWidget);
  });

  testWidgets(
    'replacement and unmount do not dispose caller controllers or apply stale operation',
    (tester) async {
      final store = _DelayedStore();
      final first = harness.Rig(store: store);
      final second = harness.Rig();
      addTearDown(first.workspace.dispose);
      addTearDown(second.workspace.dispose);
      await first.workspace.bindAuth(harness.auth('A'), harness.a);
      await second.workspace.bindAuth(harness.auth('B'), harness.b);
      await tester.pumpWidget(view(first));
      final gate = Completer<void>();
      store.gate = gate;
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey));
      await tester.pump();
      await tester.pumpWidget(view(second));
      gate.complete();
      await tester.pumpAndSettle();
      expect(second.workspace.state.editor.draft, isNull);
      await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
      expect(second.workspace.state.editor.draft, isNotNull);
      await tester.pumpWidget(const SizedBox());
      expect(second.workspace.setTitle('Still caller owned'), isTrue);
      expect(first.workspace.setTitle('First still owned'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'composed view scrolls at narrow widths and large text without overflow',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await rig.workspace.begin(harness.draft());
      for (final width in [320.0, 390.0]) {
        tester.view.physicalSize = Size(width, 740);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.8)),
              child: child!,
            ),
            home: Scaffold(
              body: WorkoutWorkspaceView(
                controller: rig.workspace,
                catalog: [option],
                exerciseLabels: const {},
                newSessionDefaults: defaults,
                chooseDate: (_) async => null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (find
            .byKey(WorkoutSessionEditorPanel.saveDraftButtonKey)
            .evaluate()
            .isEmpty) {
          await tap(tester, WorkoutSessionEditorPanel.moreActionsKey);
        }
        await tester.ensureVisible(
          find.byKey(WorkoutSessionEditorPanel.saveDraftButtonKey),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );

  testWidgets(
    'composition saves only after preview approval, then history can be reached',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await tester.pumpWidget(view(rig));
      await tap(tester, WorkoutWorkspaceFrame.newSessionButtonKey);
      await tap(tester, WorkoutSessionEditorPanel.moreActionsKey);
      await tap(tester, WorkoutSessionEditorPanel.saveDraftButtonKey);
      expect(rig.gateway.previews, 1);
      expect(rig.gateway.writes, 0);
      expect(rig.workspace.state.editor.persisted, isNull);
      expect(
        find.byKey(WorkoutSessionEditorPanel.saveConfirmDialogKey),
        findsOneWidget,
      );
      await tap(tester, WorkoutSessionEditorPanel.guardDialogApproveKey);
      expect(rig.workspace.state.editor.persisted!.status, WorkoutStatus.draft);
      expect(rig.gateway.writes, 1);
      await tap(tester, WorkoutWorkspaceFrame.historyTabKey);
      expect(find.byType(WorkoutSessionEditorPanel), findsNothing);
      expect(rig.workspace.state.editor.hasUnsavedChanges, isFalse);
    },
  );
}
