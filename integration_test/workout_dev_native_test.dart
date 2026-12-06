import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_server_preview.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/application/workout_workspace_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/domain/workout_summary.dart';
import 'package:noura/features/workout/data/supabase_workout_read_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_write_gateway.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_set_row.dart';
import 'package:noura/features/workout/presentation/widgets/workout_host_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_view.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_frame.dart';
import 'package:noura/main_workout_dev.dart' as app;
import 'package:supabase_flutter/supabase_flutter.dart';

const _run = String.fromEnvironment('NOURA_WORKOUT_RUN_ID');
const _owners = {
  'A': '618d36e7-fbef-4ae2-91f4-48f05e3e9a1e',
  'B': '5effae06-c2c7-4d3a-b9fe-bec8f25ee050',
};

/// Test-only fault injection: the real SDK commits, then its success response is
/// deliberately discarded before the controller sees it. No production hook.
class _DiscardSuccess implements WorkoutConfirmedSessionGateway {
  _DiscardSuccess(this.delegate);
  final WorkoutConfirmedSessionGateway delegate;
  int? appliedVersion;
  @override
  Future<WorkoutSavedSession> load(WorkoutIdentity identity, String id) =>
      delegate.load(identity, id);
  @override
  Future<WorkoutSaveResult> save(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) => delegate.save(identity, command);
  @override
  Future<WorkoutRemotePreview> preview(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) => delegate.preview(identity, command);
  @override
  Future<WorkoutSaveResult> saveConfirmed(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
    WorkoutServerConfirmation confirmation,
  ) async {
    final result = await delegate.saveConfirmed(
      identity,
      command,
      confirmation,
    );
    appliedVersion = result.saved.version;
    throw const WorkoutWriteFailure();
  }
}

Future<Map<String, dynamic>> bridge(
  String path, [
  Map<String, Object?>? value,
]) async {
  final http = HttpClient();
  try {
    final uri = Uri.parse('http://127.0.0.1:8898/$_run/$path');
    final request = value == null
        ? await http.getUrl(uri)
        : await http.postUrl(uri);
    if (value != null) {
      final body = utf8.encode(jsonEncode(value));
      request.headers.contentType = ContentType.json;
      request.contentLength = body.length;
      request.add(body);
    }
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw StateError('Native bridge declined action');
    }
    return jsonDecode(await utf8.decoder.bind(response).join())
        as Map<String, dynamic>;
  } finally {
    http.close(force: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'bounded Android production host Workout acceptance',
    (tester) async {
      final checks = <String>[];
      final journal = <String, Object?>{
        'run_id': _run,
        'ids': <String>[],
        'commands': <Object>[],
      };
      Future<void> check(String label, bool valid) async {
        if (!valid) throw StateError('Native assertion: $label');
        checks.add(label);
        await bridge('journal', {...journal, 'checks': checks});
      }

      Future<void> waitFor(bool Function() condition, String label) async {
        for (var n = 0; n < 160; n++) {
          await tester.pump(const Duration(milliseconds: 250));
          if (condition()) return;
        }
        throw StateError('Native wait: $label');
      }

      try {
        final cfg = await bridge('config');
        await bridge('start', {'run_id': _run, 'phase': cfg['phase']});
        await app.main();
        await tester.pump();
        final client = Supabase.instance.client;
        final container = ProviderScope.containerOf(
          tester.element(find.byType(NouraApp)),
        );
        Future<void> login(String role) async {
          final credentials = await bridge('credentials/$role');
          try {
            await client.auth.signInWithPassword(
              email: credentials['email'] as String,
              password: credentials['password'] as String,
            );
          } catch (_) {
            throw StateError('Native SDK login failed');
          } finally {
            credentials.clear();
          }
          final verified = await client.auth.getUser();
          await check(
            'SDK $role verified exact UID',
            verified.user?.id == _owners[role],
          );
          await waitFor(
            () =>
                container
                    .read(authControllerProvider)
                    .session
                    .onboardingComplete &&
                container.read(authControllerProvider).session.userId ==
                    _owners[role],
            'profile complete',
          );
        }

        Future<WorkoutWorkspaceController> openWorkout() async {
          await tester.pump(const Duration(seconds: 1));
          GoRouter.of(
            tester.element(find.byType(Scaffold).first),
          ).go('/workout');
          await waitFor(
            () =>
                find.byType(WorkoutWorkspaceView).evaluate().length == 1 &&
                tester
                        .widget<WorkoutWorkspaceView>(
                          find.byType(WorkoutWorkspaceView),
                        )
                        .controller
                        .state
                        .phase ==
                    WorkoutWorkspacePhase.ready,
            'Workout host ready',
          );
          return tester
              .widget<WorkoutWorkspaceView>(find.byType(WorkoutWorkspaceView))
              .controller;
        }

        if (cfg['phase'] == 'recover') {
          await check(
            'pending cold SDK session restored as A',
            client.auth.currentSession?.user.id == _owners['A'],
          );
          await waitFor(
            () => container
                .read(authControllerProvider)
                .session
                .onboardingComplete,
            'pending restored profile',
          );
          final verified = await client.auth.getUser();
          await check(
            'pending cold owner verified by server',
            verified.user?.id == _owners['A'],
          );
          final workspace = await openWorkout();
          final edge = cfg['edge'] as Map;
          final pending = workspace.state.editor.pending;
          await check(
            'cold native SQLite restores exact pending key and locks navigation',
            pending?.command.key == edge['pending_key'] &&
                workspace.state.editor.phase == WorkoutSessionPhase.ambiguous &&
                !workspace.state.canNavigate,
          );
          await check(
            'pending challenge has genuinely expired before replay',
            DateTime.now().toUtc().isAfter(pending!.confirmation!.expiresAt),
          );
          journal['pending_key'] = pending.command.key;
          journal['session_id'] = pending.command.draft.id;
          final retry = find.byKey(WorkoutWorkspaceFrame.retryPendingButtonKey);
          await tester.ensureVisible(retry);
          await tester.tap(retry);
          await waitFor(
            () =>
                workspace.state.editor.phase == WorkoutSessionPhase.saved ||
                workspace.state.editor.phase == WorkoutSessionPhase.failed ||
                workspace.state.editor.phase == WorkoutSessionPhase.conflict,
            'pending replay settlement',
          );
          final result = workspace.state.editor.result;
          await check(
            'native UI exact-key retry replays original v4 receipt',
            result?.replayed == true &&
                result?.saved.version == 4 &&
                result?.commandKey == edge['pending_key'],
          );
          final summary = result!.saved.draft
              .validate(
                completing: true,
                today: tester
                    .widget<WorkoutHostPanel>(find.byType(WorkoutHostPanel))
                    .host
                    .currentDate(),
                retainedDate: result.saved.draft.date,
                ownerId: _owners['A']!,
              )
              .summary!;
          await check(
            'pending recovery retains 4 working2150 and clears only exact receipt',
            summary.workingSets == 4 &&
                summary.externalVolumeDecimal == '2150.00' &&
                await container
                        .read(workoutCommandStoreProvider)
                        .load(_owners['A']!) ==
                    null,
          );
          expect(tester.takeException(), isNull);
          await bridge('result', {
            'status': 'PASS_D3_PENDING_COLD_REPLAY',
            'checks': checks,
            ...journal,
          });
          return;
        }

        if (cfg['phase'] == 'edge') {
          await login('B');
          var workspace = await openWorkout();
          final host = tester
              .widget<WorkoutHostPanel>(find.byType(WorkoutHostPanel))
              .host;
          final day = host.currentDate();
          String allocate() {
            final value = newWorkoutUuid();
            (journal['ids'] as List<String>).add(value);
            return value;
          }

          WorkoutExerciseDraft entry(
            String exercise,
            WorkoutSide side,
            String load,
            String reps,
          ) {
            final option = host.context!.catalog.singleWhere(
              (e) => e.exerciseId == exercise,
            );
            return option
                .createEntry(entryId: allocate(), side: side)
                .withSets([
                  WorkoutSetInput(
                    id: allocate(),
                    mode: option.mode,
                    kind: WorkoutSetKind.working,
                    performed: true,
                    loadText: load,
                    repsText: reps,
                  ),
                ]);
          }

          WorkoutSessionDraft draft(
            String title,
            List<WorkoutExerciseDraft> entries,
          ) => WorkoutSessionDraft(
            id: allocate(),
            date: day,
            timezoneIana: 'Asia/Ho_Chi_Minh',
            createdAt: DateTime.now().toUtc(),
            title: title,
            exercises: entries,
          );
          Future<WorkoutSavedSession> save(
            WorkoutSessionDraft draft,
            WorkoutStatus status,
          ) async {
            await bridge('journal', journal);
            await check(
              'native B fixture begins exact UUID',
              await workspace.begin(draft),
            );
            final preview = await workspace.prepareSave(target: status);
            await check('native B real server preview', preview != null);
            (journal['commands'] as List<Object>).add({
              'key': preview!.command.key,
              'session': draft.id,
              'owner': _owners['B'],
            });
            await bridge('journal', journal);
            await check(
              'native B explicit confirm saved',
              await workspace.confirm(preview),
            );
            return workspace.state.editor.persisted!;
          }

          final bodyweight = await save(
            draft('M2 D3 bodyweight $_run', [
              entry('noura-ex-pushup-reps-v1', WorkoutSide.bilateral, '', '20'),
            ]),
            WorkoutStatus.completed,
          );
          final bodySummary = bodyweight.draft
              .validate(completing: true, today: day, ownerId: _owners['B']!)
              .summary!;
          await check(
            'native reps-only load null volume NA and PR20',
            bodySummary.externalVolumeDecimal == null &&
                bodySummary.repsOnlyWorkingSets == 1 &&
                bodySummary.perExercise.values.single.best.set.reps == 20,
          );
          final row = await save(
            draft('M2 D3 sides $_run', [
              entry('noura-ex-row-dumbbell-v1', WorkoutSide.left, '25', '12'),
              entry('noura-ex-row-dumbbell-v1', WorkoutSide.right, '25', '10'),
            ]),
            WorkoutStatus.completed,
          );
          final rowSummary = row.draft
              .validate(completing: true, today: day, ownerId: _owners['B']!)
              .summary!;
          await check(
            'native left right PR remain separate without doubling',
            rowSummary.perExercise.length == 2 &&
                rowSummary.externalVolumeDecimal == '550.00' &&
                rowSummary.perExercise.keys.map((k) => k.side).toSet().length ==
                    2,
          );
          final partial = draft('M2 D3 partial $_run', [
            entry('noura-ex-pushup-reps-v1', WorkoutSide.bilateral, '', ''),
          ]);
          await bridge('journal', journal);
          await check(
            'native partial draft begins',
            await workspace.begin(partial),
          );
          await check(
            'native complete rejects blank reps',
            await workspace.prepareSave(target: WorkoutStatus.completed) ==
                null,
          );
          final partialPreview = await workspace.prepareSave(
            target: WorkoutStatus.draft,
          );
          await check(
            'native partial draft permits server preview',
            partialPreview != null,
          );
          (journal['commands'] as List<Object>).add({
            'key': partialPreview!.command.key,
            'session': partial.id,
            'owner': _owners['B'],
          });
          await bridge('journal', journal);
          await check(
            'native incomplete draft survives save and reload',
            await workspace.confirm(partialPreview) &&
                await workspace.openSession(partial.id) &&
                workspace.state.editor.persisted!.status ==
                    WorkoutStatus.draft &&
                workspace
                    .state
                    .editor
                    .persisted!
                    .draft
                    .exercises
                    .single
                    .sets
                    .single
                    .repsText
                    .isEmpty,
          );
          final warning = draft('M2 D3 warning cancel $_run', [
            entry('noura-ex-row-dumbbell-v1', WorkoutSide.left, '300.01', '31'),
          ]);
          await bridge('journal', journal);
          await check(
            'native warning draft begins',
            await workspace.begin(warning),
          );
          final warned = await workspace.prepareSave(
            target: WorkoutStatus.completed,
          );
          await check(
            'native warning server review required',
            warned != null && warned.warnings.length >= 2,
          );
          (journal['commands'] as List<Object>).add({
            'key': warned!.command.key,
            'session': warning.id,
            'owner': _owners['B'],
            'outcome': 'preview_cancelled',
          });
          await bridge('journal', journal);
          await check(
            'native warning cancel creates no session',
            workspace.cancelPreview() &&
                (await client
                        .from('workout_sessions')
                        .select('id')
                        .eq('id', warning.id))
                    .isEmpty,
          );
          await client.auth.signOut(scope: SignOutScope.local);
          await waitFor(
            () => !container.read(authControllerProvider).session.isSignedIn,
            'edge B logout',
          );
          await login('A');
          workspace = await openWorkout();
          final activeHost = tester
              .widget<WorkoutHostPanel>(find.byType(WorkoutHostPanel))
              .host;
          final config = SupabaseConfig.fromEnvironment();
          final reader = SupabaseWorkoutReadGateway(
            config: config,
            source: activeHost.source,
          );
          final writer = SupabaseWorkoutWriteGateway(
            config: config,
            source: activeHost.source,
            reader: reader,
          );
          final fault = _DiscardSuccess(writer);
          final store = container.read(workoutCommandStoreProvider);
          final controller = WorkoutSessionController(
            gateway: fault,
            store: store,
            newId: newWorkoutUuid,
            todayForTimezone: (_) => activeHost.currentDate(),
          );
          final identity = activeHost.source.identity!;
          await controller.activate(identity);
          final sessionId = (cfg['seed'] as Map)['session_id'] as String;
          await check(
            'fault injection opens exact v3 core fixture',
            await controller.open(sessionId) &&
                controller.state.persisted!.version == 3,
          );
          final original = controller.state.draft!;
          await check(
            'fault injection edits title only',
            controller.edit(
              WorkoutSessionDraft(
                id: original.id,
                date: original.date,
                timezoneIana: original.timezoneIana,
                createdAt: original.createdAt,
                title: '${original.title} recovered',
                exercises: original.exercises,
              ),
            ),
          );
          final preview = await controller.requestServerPreview(
            controller.preview(target: WorkoutStatus.completed)!,
          );
          await check(
            'fault injection uses real server preview',
            preview != null,
          );
          journal['pending_key'] = preview!.command.key;
          journal['pending_session_id'] = sessionId;
          journal['pending_expires_at'] = preview.confirmation!.expiresAt
              .toIso8601String();
          journal['fault_injection'] =
              'discard actual success response after SDK commit';
          (journal['commands'] as List<Object>).add({
            'key': preview.command.key,
            'session': sessionId,
            'owner': _owners['A'],
            'expected_version': 3,
          });
          await bridge('journal', journal);
          await check(
            'real commit with discarded response leaves native ambiguous pending',
            !await controller.confirm(preview) &&
                fault.appliedVersion == 4 &&
                controller.state.phase == WorkoutSessionPhase.ambiguous &&
                (await store.load(_owners['A']!))?.command.key ==
                    preview.command.key,
          );
          controller.dispose();
          writer.dispose();
          reader.dispose();
          await client.auth.signOut(scope: SignOutScope.local);
          await waitFor(
            () => !container.read(authControllerProvider).session.isSignedIn,
            'pending A logout',
          );
          await login('B');
          workspace = await openWorkout();
          await check(
            'B cannot load or clear A native pending',
            workspace.state.editor.pending == null &&
                (await store.load(_owners['A']!))?.command.key ==
                    preview.command.key,
          );
          await client.auth.signOut(scope: SignOutScope.local);
          await waitFor(
            () => !container.read(authControllerProvider).session.isSignedIn,
            'pending B logout',
          );
          await login('A');
          workspace = await openWorkout();
          await check(
            'A-B-A restores exact ambiguous pending and blocks new edits',
            workspace.state.editor.pending?.command.key ==
                    preview.command.key &&
                workspace.state.editor.phase == WorkoutSessionPhase.ambiguous &&
                !workspace.state.canNavigate,
          );
          expect(tester.takeException(), isNull);
          await bridge('result', {
            'status': 'PASS_D3_EDGE_PENDING_RESTART_READY',
            'checks': checks,
            ...journal,
          });
          return;
        }

        if (cfg['phase'] == 'verify') {
          await check(
            'cold process restored SDK session without login',
            client.auth.currentSession?.user.id == _owners['A'],
          );
          await waitFor(
            () => container
                .read(authControllerProvider)
                .session
                .onboardingComplete,
            'restored profile',
          );
          final verified = await client.auth.getUser();
          await check(
            'cold restored session verified by server',
            verified.user?.id == _owners['A'],
          );
          final workspace = await openWorkout();
          final seed = cfg['seed'] as Map;
          journal['session_id'] = seed['session_id'];
          await check(
            'cold reopen exact saved session',
            await workspace.openSession(seed['session_id'] as String),
          );
          final saved = workspace.state.editor.persisted!;
          final summary = saved.draft
              .validate(
                completing: true,
                today: tester
                    .widget<WorkoutHostPanel>(find.byType(WorkoutHostPanel))
                    .host
                    .currentDate(),
                retainedDate: saved.draft.date,
                ownerId: _owners['A']!,
              )
              .summary!;
          await check(
            'cold reopen keeps v3 4 working 2150.00',
            saved.version == 3 &&
                summary.workingSets == 4 &&
                summary.externalVolumeDecimal == '2150.00',
          );
          await tester.pump();
          expect(
            find.byKey(WorkoutSessionEditorPanel.titleFieldKey),
            findsOneWidget,
          );
          await check(
            'cold native queue has no unresolved command',
            await container
                    .read(workoutCommandStoreProvider)
                    .load(_owners['A']!) ==
                null,
          );
          expect(tester.takeException(), isNull);
          await bridge('result', {
            'status': 'PASS_D3_COLD_REOPEN',
            'checks': checks,
            ...journal,
          });
          return;
        }
        await login('A');
        var workspace = await openWorkout();
        await check(
          'Android gate and real durable store enabled',
          container.read(workoutWriteEnabledProvider) &&
              container.read(workoutCommandStoreProvider).isDurable,
        );
        await check(
          'initial native pending absent',
          await container
                  .read(workoutCommandStoreProvider)
                  .load(_owners['A']!) ==
              null,
        );
        final host = tester
            .widget<WorkoutHostPanel>(find.byType(WorkoutHostPanel))
            .host;
        final day = host.currentDate();
        String id() {
          final value = newWorkoutUuid();
          (journal['ids'] as List<String>).add(value);
          return value;
        }

        WorkoutExerciseDraft entry(
          String exercise,
          List<(String, String, WorkoutSetKind)> rows,
        ) {
          final option = host.context!.catalog.singleWhere(
            (e) => e.exerciseId == exercise,
          );
          return option
              .createEntry(entryId: id(), side: WorkoutSide.bilateral)
              .withSets([
                for (final row in rows)
                  WorkoutSetInput(
                    id: id(),
                    mode: option.mode,
                    kind: row.$3,
                    performed: true,
                    loadText: row.$1,
                    repsText: row.$2,
                  ),
              ]);
        }

        final draft = WorkoutSessionDraft(
          id: id(),
          date: day,
          timezoneIana: 'Asia/Ho_Chi_Minh',
          createdAt: DateTime.now().toUtc(),
          title: 'M2 D3 $_run',
          exercises: [
            entry('noura-ex-bench-barbell-v1', [
              ('80', '8', WorkoutSetKind.working),
              ('80', '10', WorkoutSetKind.working),
              ('85', '5', WorkoutSetKind.working),
              ('20', '10', WorkoutSetKind.warmup),
            ]),
            entry('noura-ex-squat-barbell-v1', [
              ('40', '5', WorkoutSetKind.working),
              ('40', '5', WorkoutSetKind.working),
            ]),
          ],
        );
        journal['session_id'] = draft.id;
        journal['date'] = day.value;
        await bridge('journal', journal);
        await check(
          'native starts exact new fixture',
          await workspace.begin(draft),
        );
        await tester.pump();
        expect(
          find.byKey(WorkoutSessionEditorPanel.titleFieldKey),
          findsOneWidget,
        );
        Future<void> saveThroughUi() async {
          final button = find.byKey(
            WorkoutSessionEditorPanel.completeSessionButtonKey,
          );
          await tester.ensureVisible(button);
          await tester.tap(button);
          await waitFor(
            () => find
                .byKey(WorkoutSessionEditorPanel.saveConfirmDialogKey)
                .evaluate()
                .isNotEmpty,
            'server confirmation dialog',
          );
          final preview = workspace.state.editor.preview!;
          (journal['commands'] as List<Object>).add({
            'key': preview.command.key,
            'session': draft.id,
            'owner': _owners['A'],
          });
          await bridge('journal', journal);
          await tester.tap(
            find.byKey(WorkoutSessionEditorPanel.guardDialogApproveKey),
          );
          await waitFor(
            () =>
                workspace.state.editor.phase == WorkoutSessionPhase.saved ||
                workspace.state.editor.phase == WorkoutSessionPhase.ambiguous ||
                workspace.state.editor.phase == WorkoutSessionPhase.failed,
            'save settlement',
          );
          await check(
            'UI confirmation settled saved',
            workspace.state.editor.phase == WorkoutSessionPhase.saved,
          );
        }

        await saveThroughUi();
        WorkoutSummary summary() => workspace.state.editor.persisted!.draft
            .validate(
              completing: true,
              today: day,
              retainedDate: day,
              ownerId: _owners['A']!,
            )
            .summary!;
        await check(
          'native AC-W1 v1 5 working 2265.00',
          workspace.state.editor.persisted!.version == 1 &&
              summary().workingSets == 5 &&
              summary().externalVolumeDecimal == '2265.00',
        );
        await workspace.showHistory();
        await workspace.refreshHistory(
          scope: WorkoutHistoryScope(
            from: day,
            to: day,
            exerciseId: 'noura-ex-bench-barbell-v1',
          ),
        );
        final found = workspace.state.history.sessions.singleWhere(
          (s) => s.id == draft.id,
        );
        final bench = WorkoutSummary.calculate(
          ownerId: _owners['A']!,
          sessions: [found],
          exerciseId: 'noura-ex-bench-barbell-v1',
        );
        await check(
          'native AC-W2 filter retains full snapshot and bench1865',
          found.exercises.length == 2 &&
              bench.workingSets == 3 &&
              bench.externalVolumeDecimal == '1865.00',
        );
        await check('reopen v1', await workspace.openSession(draft.id));
        final benchSet = draft.exercises.first.sets[2];
        await tester.pump();
        final reps = find.byKey(WorkoutSetRow.repsFieldKey(benchSet.id));
        await tester.ensureVisible(reps);
        await tester.enterText(reps, '6');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await saveThroughUi();
        await check(
          'native AC-W3 UI85x6 produces2350',
          workspace.state.editor.persisted!.version == 2 &&
              summary().externalVolumeDecimal == '2350.00',
        );
        await check(
          'native remove exact squat set',
          workspace.removeSet(
            draft.exercises[1].entryId,
            draft.exercises[1].sets[1].id,
          ),
        );
        await tester.pump();
        await saveThroughUi();
        await check(
          'native AC-W3 v3 4 working2150',
          workspace.state.editor.persisted!.version == 3 &&
              summary().workingSets == 4 &&
              summary().externalVolumeDecimal == '2150.00',
        );
        await check(
          'native pending settled after all writes',
          await container
                  .read(workoutCommandStoreProvider)
                  .load(_owners['A']!) ==
              null,
        );
        await workspace.showHistory();
        await client.auth.signOut(scope: SignOutScope.local);
        await waitFor(
          () => !container.read(authControllerProvider).session.isSignedIn,
          'logout',
        );
        await check(
          'logout closes dev gate',
          !container.read(workoutWriteEnabledProvider),
        );
        await login('B');
        workspace = await openWorkout();
        await workspace.refreshHistory();
        await check(
          'native B history excludes A fixture',
          workspace.state.history.sessions.every((s) => s.id != draft.id),
        );
        await client.auth.signOut(scope: SignOutScope.local);
        await waitFor(
          () => !container.read(authControllerProvider).session.isSignedIn,
          'B logout',
        );
        await login('A');
        workspace = await openWorkout();
        await check(
          'native A-B-A reopens exact v3',
          await workspace.openSession(draft.id) &&
              workspace.state.editor.persisted!.version == 3,
        );
        journal['final_version'] = 3;
        await bridge('journal', {...journal, 'checks': checks});
        expect(tester.takeException(), isNull);
        await bridge('result', {
          'status': 'PASS_D3_NATIVE_CORE',
          'checks': checks,
          ...journal,
        });
      } catch (error) {
        await bridge('result', {
          'status': 'BLOCKED_D3_NATIVE',
          'error_type': error.runtimeType.toString(),
          if (error is StateError) 'failure_label': error.message.toString(),
          'checks': checks,
          ...journal,
        });
        rethrow;
      }
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
