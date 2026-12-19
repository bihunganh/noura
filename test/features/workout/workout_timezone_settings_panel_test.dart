import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/workout/application/workout_timezone_settings_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_host_context_loader.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/data/supabase_workout_timezone_gateway.dart';
import 'package:noura/features/workout/presentation/widgets/workout_timezone_settings_panel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_workout_session_source_test.dart' as sdk;
import 'workout_workspace_controller_test.dart' as harness;

class _FakeTimezoneGateway implements WorkoutTimezoneGateway {
  String? zone;
  int version = 0;
  int reads = 0;
  int writes = 0;
  Completer<void>? readGate;
  Completer<void>? writeGate;
  Object? readError;
  WorkoutTimezoneFailure? writeError;
  bool applyBeforeError = false;
  final List<String> savedZones = [];

  @override
  Future<WorkoutTimezonePreference> read(WorkoutSessionLease lease) async {
    reads++;
    final gate = readGate;
    readGate = null;
    if (gate != null) await gate.future;
    final error = readError;
    readError = null;
    if (error != null) throw error;
    return WorkoutTimezonePreference(
      identity: lease.identity,
      timezoneIana: zone,
      version: version,
      updatedAt: version == 0 ? null : DateTime.utc(2026, 12, 4),
    );
  }

  @override
  Future<WorkoutTimezoneBinding> readBinding(WorkoutSessionLease lease) async {
    final pref = await read(lease);
    if (!pref.configured) {
      throw const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.notConfigured,
      );
    }
    return WorkoutTimezoneBinding(
      identity: lease.identity,
      timezoneIana: pref.timezoneIana!,
    );
  }

  @override
  Future<WorkoutTimezonePreference> save(
    WorkoutSessionLease lease, {
    required WorkoutTimezonePreference previous,
    required String timezoneIana,
  }) async {
    writes++;
    savedZones.add(timezoneIana);
    final gate = writeGate;
    writeGate = null;
    if (gate != null) await gate.future;
    final error = writeError;
    writeError = null;
    if (error != null && !applyBeforeError) throw error;
    zone = timezoneIana;
    version = previous.version + 1;
    if (error != null) throw error;
    return WorkoutTimezonePreference(
      identity: lease.identity,
      timezoneIana: zone,
      version: version,
      updatedAt: DateTime.utc(2026, 12, 4),
    );
  }
}

const _sampleOptions = <String, String>{
  'Asia/Ho_Chi_Minh': 'Việt Nam (TP. Hồ Chí Minh)',
  'Asia/Tokyo': 'Nhật Bản (Tokyo)',
  'Europe/Berlin': 'Đức (Berlin)',
  'UTC': 'Giờ phối hợp quốc tế',
};

Widget _wrap(Widget child, {double textScale = 1.0}) {
  return MaterialApp(
    theme: NouraTheme.light,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: SafeArea(
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      ),
    ),
  );
}

String? _currentDefaultText(WidgetTester tester) => tester
    .widget<Text>(
      find.byKey(WorkoutTimezoneSettingsPanel.currentDefaultValueKey),
    )
    .data;

FilledButton _saveButton(WidgetTester tester) => tester.widget<FilledButton>(
  find.descendant(
    of: find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey),
    matching: find.byType(FilledButton),
  ),
);

OutlinedButton _reloadButton(WidgetTester tester) =>
    tester.widget<OutlinedButton>(
      find.descendant(
        of: find.byKey(WorkoutTimezoneSettingsPanel.reloadButtonKey),
        matching: find.byType(OutlinedButton),
      ),
    );

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

void main() {
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late ValueNotifier<AuthSessionState> auth;
  late _FakeTimezoneGateway gateway;
  final controllers = <WorkoutTimezoneSettingsController>[];

  Future<void> installSession(String owner, String sid) async {
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': sdk.jwt(
          owner,
          sid,
          DateTime.now().toUtc().add(const Duration(hours: 1)),
        ),
        'token_type': 'bearer',
        'refresh_token': 'synthetic',
        'user': {'id': owner},
      }),
    );
    await sdk.drain();
  }

  WorkoutTimezoneSettingsController createController({
    _FakeTimezoneGateway? customGateway,
  }) {
    final controller = WorkoutTimezoneSettingsController(
      source: source,
      auth: auth,
      gateway: customGateway ?? gateway,
    );
    controllers.add(controller);
    return controller;
  }

  setUp(() async {
    controllers.clear();
    gateway = _FakeTimezoneGateway();
    client = SupabaseClient(
      'http://127.0.0.1:9',
      'synthetic',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await installSession('A', sdk.sidA);
    source = SupabaseWorkoutSessionSource(client);
    await sdk.drain();
    auth = ValueNotifier(harness.auth('A'));
  });

  tearDown(() async {
    for (final c in controllers) {
      c.dispose();
    }
    controllers.clear();
    source.dispose();
    auth.dispose();
    await client.dispose();
  });

  final longOptions = {
    for (var i = 0; i < 300; i++) 'Region/Place$i': 'Region/Place$i',
    'Asia/Ho_Chi_Minh': 'Asia/Ho_Chi_Minh',
    'America/New_York': 'America/New_York',
  };

  testWidgets(
    '8009 Vietnam shortcut and save stay in the first mobile viewport without writing on select',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 780);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late WorkoutTimezoneSettingsController controller;
      await tester.runAsync(() async {
        controller = createController();
        await sdk.drain();
      });
      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: longOptions,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Việt Nam'), findsOneWidget);
      expect(find.text('Asia/Ho_Chi_Minh'), findsOneWidget);
      expect(find.text('Region/Place299'), findsNothing);
      expect(controller.state.selection, isNull);
      expect(_saveButton(tester).onPressed, isNull);
      await tester.tap(
        find.byKey(WorkoutTimezoneSettingsPanel.optionKey('Asia/Ho_Chi_Minh')),
      );
      await tester.pumpAndSettle();
      expect(controller.state.selection, 'Asia/Ho_Chi_Minh');
      expect(gateway.writes, 0);
      final save = find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey);
      expect(tester.getBottomLeft(save).dy, lessThan(780));
      await tester.runAsync(() async {
        await tester.tap(save);
        await sdk.drain();
      });
      await tester.pumpAndSettle();
      expect(gateway.savedZones, ['Asia/Ho_Chi_Minh']);
      expect(_saveButton(tester).onPressed, isNull);
    },
  );

  for (final switchAccount in [false, true]) {
    testWidgets(
      '8009 international search with no Vietnam option, account switch $switchAccount',
      (tester) async {
        late WorkoutTimezoneSettingsController controller;
        await tester.runAsync(() async {
          controller = createController();
          await sdk.drain();
        });
        await tester.pumpWidget(
          _wrap(
            WorkoutTimezoneSettingsPanel(
              controller: controller,
              timezoneOptions: {...longOptions}..remove('Asia/Ho_Chi_Minh'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Việt Nam'), findsNothing);
        expect(controller.state.selection, isNull);
        await _tapVisible(
          tester,
          find.byKey(WorkoutTimezoneSettingsPanel.searchButtonKey),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'new york');
        await tester.pumpAndSettle();
        if (switchAccount) {
          await tester.runAsync(() async {
            await installSession('B', sdk.sidB);
            auth.value = harness.auth('B');
            await sdk.drain();
          });
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('America/New_York'));
        await tester.pumpAndSettle();
        expect(
          controller.state.selection,
          switchAccount ? null : 'America/New_York',
        );
        expect(_saveButton(tester).onPressed == null, switchAccount);
        expect(gateway.writes, 0);
      },
    );
  }

  for (final change in ['selection', 'account', 'unmount']) {
    testWidgets('old save callback is invalid after $change', (tester) async {
      late WorkoutTimezoneSettingsController controller;
      await tester.runAsync(() async {
        controller = createController();
        await sdk.drain();
      });
      controller.select('Asia/Tokyo');
      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: _sampleOptions,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final oldSave = _saveButton(tester).onPressed!;
      if (change == 'unmount') {
        await tester.pumpWidget(const SizedBox());
      }
      await tester.runAsync(() async {
        if (change == 'account') {
          await installSession('B', sdk.sidB);
          auth.value = harness.auth('B');
          await sdk.drain();
          controller.select('Europe/Berlin');
        } else if (change == 'selection') {
          controller.select('Europe/Berlin');
        }
        // Deliberately do not rebuild the old button before invoking its queued action.
        oldSave();
        await sdk.drain();
      });
      expect(gateway.writes, 0);
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
    'missing default emits no initial write; explicit choice passes zone ID and saves only on Lưu mặc định; unchanged choice disables Save and preserves existing draft',
    (tester) async {
      late WorkoutTimezoneSettingsController controller;
      final workspaceRig = harness.Rig();
      addTearDown(workspaceRig.workspace.dispose);

      await tester.runAsync(() async {
        await workspaceRig.workspace.bindAuth(auth.value, source.identity);
        await workspaceRig.workspace.begin(harness.draft());
        controller = createController();
        await sdk.drain();
      });
      final existingDraft = workspaceRig.workspace.state.editor.draft;

      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: _sampleOptions,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.missing);
      expect(gateway.writes, 0);
      expect(_currentDefaultText(tester), 'Chưa thiết lập');
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.scopeNoticeKey),
        findsOneWidget,
      );
      expect(_saveButton(tester).onPressed, isNull);

      // Selecting passes zone ID ('Asia/Tokyo'), not friendly label, and does NOT auto-save.
      await _tapVisible(
        tester,
        find.byKey(WorkoutTimezoneSettingsPanel.optionKey('Asia/Tokyo')),
      );
      await tester.pumpAndSettle();

      expect(controller.state.selection, 'Asia/Tokyo');
      expect(gateway.writes, 0);
      expect(_saveButton(tester).onPressed, isNotNull);

      // Explicit Save writes once, updates confirmed default, disables unchanged Save, preserves draft.
      final saveFinder = find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey);
      await tester.ensureVisible(saveFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(saveFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(gateway.writes, 1);
      expect(gateway.savedZones, ['Asia/Tokyo']);
      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.ready);
      expect(_currentDefaultText(tester), 'Nhật Bản (Tokyo)');
      expect(_saveButton(tester).onPressed, isNull);
      expect(
        identical(existingDraft, workspaceRig.workspace.state.editor.draft),
        isTrue,
      );
    },
  );

  testWidgets(
    'loading shows progress without fake saved zone; failed read shows safe message and reloads without guessing',
    (tester) async {
      final readGate = Completer<void>();
      gateway.readGate = readGate;
      gateway.readError = StateError('INTERNAL_SECRET_STACK');
      late WorkoutTimezoneSettingsController controller;
      await tester.runAsync(() async {
        controller = createController();
      });

      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: _sampleOptions,
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.loadingKey),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey),
        findsNothing,
      );
      expect(find.textContaining('Asia/Ho_Chi_Minh'), findsNothing);
      expect(find.textContaining('UTC'), findsNothing);

      await tester.runAsync(() async {
        readGate.complete();
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.failed);
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.failedKey),
        findsOneWidget,
      );
      expect(find.textContaining('INTERNAL_SECRET_STACK'), findsNothing);
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.pickerSectionKey),
        findsNothing,
      );
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey),
        findsNothing,
      );
      expect(_reloadButton(tester).onPressed, isNotNull);

      final reloadFinder = find.byKey(
        WorkoutTimezoneSettingsPanel.reloadButtonKey,
      );
      await tester.runAsync(() async {
        await tester.tap(reloadFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(gateway.reads, 2);
      expect(gateway.writes, 0);
      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.missing);
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.contentKey),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'saving immediately locks picker, Save, and reload and prevents duplicate click or keyboard dispatch',
    (tester) async {
      gateway.zone = 'Asia/Ho_Chi_Minh';
      gateway.version = 1;
      late WorkoutTimezoneSettingsController controller;
      await tester.runAsync(() async {
        controller = createController();
        await sdk.drain();
      });

      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: _sampleOptions,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _tapVisible(
        tester,
        find.byKey(WorkoutTimezoneSettingsPanel.optionKey('Asia/Tokyo')),
      );
      await tester.pumpAndSettle();

      final writeGate = Completer<void>();
      gateway.writeGate = writeGate;

      final saveFinder = find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey);
      await tester.ensureVisible(saveFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(saveFinder);
      });
      await tester.pump();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.saving);
      expect(gateway.writes, 1);
      expect(_saveButton(tester).onPressed, isNull);
      expect(_reloadButton(tester).onPressed, isNull);

      // Duplicate pointer taps, keyboard dispatch, option taps, and reload taps are all ignored.
      await tester.runAsync(() async {
        await tester.tap(saveFinder, warnIfMissed: false);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.tap(
          find.byKey(WorkoutTimezoneSettingsPanel.optionKey('UTC')),
          warnIfMissed: false,
        );
        await tester.tap(
          find.byKey(WorkoutTimezoneSettingsPanel.reloadButtonKey),
          warnIfMissed: false,
        );
      });
      await tester.pump();

      expect(gateway.writes, 1);
      expect(gateway.reads, 1);
      expect(controller.state.selection, 'Asia/Tokyo');

      await tester.runAsync(() async {
        writeGate.complete();
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.ready);
      expect(controller.state.preference?.timezoneIana, 'Asia/Tokyo');
      expect(gateway.writes, 1);
      expect(_saveButton(tester).onPressed, isNull);
      expect(_reloadButton(tester).onPressed, isNotNull);
    },
  );

  testWidgets(
    'empty options and omitted stored zone show fallback zone ID read-only without asserting or auto-selecting',
    (tester) async {
      gateway.zone = 'Pacific/Auckland';
      gateway.version = 2;
      late WorkoutTimezoneSettingsController controller;
      await tester.runAsync(() async {
        controller = createController();
        await sdk.drain();
      });

      // Empty options map: no assertion, no invented choice, stored zone visible read-only.
      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: const {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.emptyOptionsKey),
        findsOneWidget,
      );
      expect(_currentDefaultText(tester), 'Pacific/Auckland');
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.omittedStoredZoneNoticeKey),
        findsOneWidget,
      );
      expect(_saveButton(tester).onPressed, isNull);
      expect(gateway.writes, 0);

      // Non-empty options that omit stored zone: still no assertion or first-item auto-selection.
      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: const {
              'UTC': 'Giờ phối hợp quốc tế',
              'Asia/Tokyo': 'Nhật Bản (Tokyo)',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(controller.state.selection, 'Pacific/Auckland');
      expect(_currentDefaultText(tester), 'Pacific/Auckland');
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.omittedStoredZoneNoticeKey),
        findsOneWidget,
      );
      expect(_saveButton(tester).onPressed, isNull);

      // User can still explicitly pick a listed option and save.
      await _tapVisible(
        tester,
        find.byKey(WorkoutTimezoneSettingsPanel.optionKey('UTC')),
      );
      await tester.pumpAndSettle();
      expect(_saveButton(tester).onPressed, isNotNull);

      final saveFinder = find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey);
      await tester.ensureVisible(saveFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(saveFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();
      expect(gateway.zone, 'UTC');
      expect(gateway.writes, 1);
    },
  );

  testWidgets(
    'invalid option selection and rejected write display controller messages and allow correction',
    (tester) async {
      late WorkoutTimezoneSettingsController controller;
      await tester.runAsync(() async {
        controller = createController();
        await sdk.drain();
      });

      const optionsWithInvalid = <String, String>{
        ' Invalid Zone ': 'Múi giờ sai định dạng',
        'UTC': 'Giờ phối hợp quốc tế',
        'Europe/Berlin': 'Đức (Berlin)',
      };

      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: optionsWithInvalid,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Invalid zone rejected by controller.select(); panel displays controller's message.
      await _tapVisible(
        tester,
        find.byKey(WorkoutTimezoneSettingsPanel.optionKey(' Invalid Zone ')),
      );
      await tester.pumpAndSettle();

      expect(controller.state.selection, isNull);
      expect(
        find.descendant(
          of: find.byKey(WorkoutTimezoneSettingsPanel.controllerMessageKey),
          matching: find.text('Hãy chọn tên múi giờ hợp lệ.'),
        ),
        findsOneWidget,
      );
      expect(_saveButton(tester).onPressed, isNull);
      expect(gateway.writes, 0);

      // Known rejected write keeps selection editable and shows controller message.
      await _tapVisible(
        tester,
        find.byKey(WorkoutTimezoneSettingsPanel.optionKey('UTC')),
      );
      await tester.pumpAndSettle();
      gateway.writeError = const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.rejected,
      );

      final saveFinder = find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey);
      await tester.ensureVisible(saveFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(saveFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(controller.state.canSelect, isTrue);
      expect(
        find.descendant(
          of: find.byKey(WorkoutTimezoneSettingsPanel.controllerMessageKey),
          matching: find.text(
            'Chưa lưu được múi giờ. Kiểm tra lựa chọn hoặc tải lại.',
          ),
        ),
        findsOneWidget,
      );

      // Correcting selection and saving succeeds.
      await _tapVisible(
        tester,
        find.byKey(WorkoutTimezoneSettingsPanel.optionKey('Europe/Berlin')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(saveFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(saveFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.ready);
      expect(controller.state.preference?.timezoneIana, 'Europe/Berlin');
      expect(gateway.writes, 2);
    },
  );

  testWidgets(
    'uncertain write and conflict lock selection/Save, offer read-only reconciliation only, and require explicit reselect after reload',
    (tester) async {
      late WorkoutTimezoneSettingsController controller;
      await tester.runAsync(() async {
        controller = createController();
        await sdk.drain();
      });

      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: _sampleOptions,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Uncertain write (actually applied on server before error).
      await _tapVisible(
        tester,
        find.byKey(WorkoutTimezoneSettingsPanel.optionKey('UTC')),
      );
      await tester.pumpAndSettle();
      gateway.applyBeforeError = true;
      gateway.writeError = const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.uncertain,
        mayHaveWritten: true,
      );

      final saveFinder = find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey);
      await tester.ensureVisible(saveFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(saveFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.uncertain);
      expect(gateway.writes, 1);
      expect(_saveButton(tester).onPressed, isNull);
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.reconciliationNoticeKey),
        findsOneWidget,
      );
      expect(find.text('Tải lại để đối chiếu'), findsOneWidget);
      expect(find.textContaining('Gửi lại'), findsNothing);
      expect(find.textContaining('Thử lưu lại'), findsNothing);

      // Picker is disabled during uncertain phase.
      final tokyoOption = find.byKey(
        WorkoutTimezoneSettingsPanel.optionKey('Asia/Tokyo'),
      );
      await tester.ensureVisible(tokyoOption);
      await tester.pumpAndSettle();
      await tester.tap(tokyoOption, warnIfMissed: false);
      await tester.pump();
      expect(controller.state.selection, 'UTC');

      // Reload performs read-only reconciliation (0 additional writes) and shows applied 'UTC'.
      final reloadFinder = find.byKey(
        WorkoutTimezoneSettingsPanel.reloadButtonKey,
      );
      await tester.ensureVisible(reloadFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(reloadFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(gateway.writes, 1);
      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.ready);
      expect(controller.state.preference?.timezoneIana, 'UTC');
      expect(_saveButton(tester).onPressed, isNull);

      // 2. Conflict: server updated elsewhere to 'Europe/Berlin'.
      await _tapVisible(tester, tokyoOption);
      await tester.pumpAndSettle();

      gateway.applyBeforeError = false;
      gateway.writeError = const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.conflict,
      );
      await tester.ensureVisible(saveFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(saveFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.conflict);
      expect(gateway.writes, 2);
      expect(_saveButton(tester).onPressed, isNull);
      expect(find.text('Tải lại để đối chiếu'), findsOneWidget);

      gateway.zone = 'Europe/Berlin';
      gateway.version = 2;
      await tester.ensureVisible(reloadFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(reloadFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      // Reload does NOT resend or reapply 'Asia/Tokyo'.
      expect(gateway.writes, 2);
      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.ready);
      expect(controller.state.preference?.timezoneIana, 'Europe/Berlin');
      expect(controller.state.selection, 'Europe/Berlin');
      expect(_saveButton(tester).onPressed, isNull);

      // User must explicitly select 'Asia/Tokyo' again and tap Save.
      await _tapVisible(tester, tokyoOption);
      await tester.pumpAndSettle();
      expect(_saveButton(tester).onPressed, isNotNull);

      await tester.ensureVisible(saveFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(saveFinder);
        await sdk.drain();
      });
      await tester.pumpAndSettle();
      expect(gateway.writes, 3);
      expect(controller.state.preference?.timezoneIana, 'Asia/Tokyo');
      expect(controller.state.preference?.version, 3);
    },
  );

  testWidgets(
    'A->B switch, same-owner new SDK session, incomplete and failed profile mask private values and discard late replies',
    (tester) async {
      gateway.zone = 'Asia/Tokyo';
      gateway.version = 1;
      late WorkoutTimezoneSettingsController controller;
      await tester.runAsync(() async {
        controller = createController();
        await sdk.drain();
      });

      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: _sampleOptions,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_currentDefaultText(tester), 'Nhật Bản (Tokyo)');

      // Start a save for owner A that stays in flight.
      await _tapVisible(
        tester,
        find.byKey(WorkoutTimezoneSettingsPanel.optionKey('UTC')),
      );
      await tester.pumpAndSettle();
      final ownerAWriteGate = Completer<void>();
      gateway.writeGate = ownerAWriteGate;
      final saveFinder = find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey);
      await tester.ensureVisible(saveFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(saveFinder);
      });
      await tester.pump();
      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.saving);

      // Incomplete profile masks all private saved/selected values immediately.
      auth.value = harness.auth('A', status: AuthStatus.signedInIncomplete);
      await tester.pumpAndSettle();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.locked);
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.lockedKey),
        findsOneWidget,
      );
      expect(find.textContaining('Tokyo'), findsNothing);
      expect(find.textContaining('UTC'), findsNothing);
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey),
        findsNothing,
      );

      // Failed profile also stays masked.
      auth.value = harness.auth('A', status: AuthStatus.failure);
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.lockedKey),
        findsOneWidget,
      );
      expect(find.textContaining('Tokyo'), findsNothing);

      // Switch to owner B whose account has no saved preference yet; then release A's stale write.
      gateway.zone = null;
      gateway.version = 0;
      await tester.runAsync(() async {
        await installSession('B', sdk.sidB);
        auth.value = harness.auth('B');
        await sdk.drain();
        ownerAWriteGate.complete();
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.missing);
      expect(controller.state.preference?.identity.ownerId, 'B');
      expect(_currentDefaultText(tester), 'Chưa thiết lập');

      // Same-owner new SDK session while a read is in flight discards the old read reply.
      final staleReadGate = Completer<void>();
      gateway.readGate = staleReadGate;
      gateway.zone = 'Asia/Ho_Chi_Minh';
      gateway.version = 1;
      final reloadFinder = find.byKey(
        WorkoutTimezoneSettingsPanel.reloadButtonKey,
      );
      await tester.ensureVisible(reloadFinder);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(reloadFinder);
      });
      await tester.pump();
      expect(
        find.byKey(WorkoutTimezoneSettingsPanel.loadingKey),
        findsOneWidget,
      );

      // New SDK session for owner B reads 'Europe/Berlin' before old read resolves.
      gateway.zone = 'Europe/Berlin';
      gateway.version = 2;
      await tester.runAsync(() async {
        await installSession('B', sdk.sidA);
        await sdk.drain();
        staleReadGate.complete();
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.ready);
      expect(controller.state.preference?.timezoneIana, 'Europe/Berlin');
      expect(_currentDefaultText(tester), 'Đức (Berlin)');
    },
  );

  testWidgets(
    'replacing controller and unmounting panel detaches listeners without disposing caller-owned controllers',
    (tester) async {
      final gatewayA = _FakeTimezoneGateway()
        ..zone = 'Asia/Ho_Chi_Minh'
        ..version = 1;
      final gatewayB = _FakeTimezoneGateway()
        ..zone = 'Asia/Tokyo'
        ..version = 1;

      late WorkoutTimezoneSettingsController controllerA;
      late WorkoutTimezoneSettingsController controllerB;
      await tester.runAsync(() async {
        controllerA = createController(customGateway: gatewayA);
        controllerB = createController(customGateway: gatewayB);
        await sdk.drain();
      });

      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controllerA,
            timezoneOptions: _sampleOptions,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_currentDefaultText(tester), 'Việt Nam (TP. Hồ Chí Minh)');

      // Swap to controllerB: panel switches cleanly and controllerA remains alive (not disposed).
      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controllerB,
            timezoneOptions: _sampleOptions,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_currentDefaultText(tester), 'Nhật Bản (Tokyo)');
      expect(controllerA.select('UTC'), isTrue);
      await tester.pump();
      // Panel follows controllerB, not controllerA.
      expect(controllerB.state.selection, 'Asia/Tokyo');

      // Unmount panel: controllerB must NOT be disposed.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(controllerB.select('Europe/Berlin'), isTrue);
      expect(controllerB.state.selection, 'Europe/Berlin');
    },
  );

  testWidgets(
    'supports 320/390 widths, 1.0/1.8 text scale, >= 48px touch targets, keyboard activation, and real SemanticsAction.tap',
    (tester) async {
      gateway.zone = 'Asia/Ho_Chi_Minh';
      gateway.version = 1;
      late WorkoutTimezoneSettingsController controller;
      await tester.runAsync(() async {
        controller = createController();
        await sdk.drain();
      });

      // 1. Responsive widths 320/390 x text scales 1.0/1.8 with >= 48px targets and zero overflow.
      for (final scenario in [
        (size: const Size(390, 844), scale: 1.0),
        (size: const Size(320, 740), scale: 1.0),
        (size: const Size(320, 740), scale: 1.8),
        (size: const Size(390, 844), scale: 1.8),
      ]) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = scenario.size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          _wrap(
            WorkoutTimezoneSettingsPanel(
              controller: controller,
              timezoneOptions: _sampleOptions,
            ),
            textScale: scenario.scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final key in [
          WorkoutTimezoneSettingsPanel.optionKey('Asia/Ho_Chi_Minh'),
          WorkoutTimezoneSettingsPanel.optionKey('Asia/Tokyo'),
          WorkoutTimezoneSettingsPanel.saveButtonKey,
          WorkoutTimezoneSettingsPanel.reloadButtonKey,
        ]) {
          final finder = find.byKey(key);
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));
        }
      }

      // Also verify 320px @ 1.8x in uncertain reconciliation phase (zero overflow, >= 48px reload).
      await tester.runAsync(() async {
        controller.select('UTC');
        gateway.writeError = const WorkoutTimezoneFailure(
          WorkoutTimezoneFailureReason.uncertain,
          mayHaveWritten: true,
        );
        await controller.saveSelection();
        await sdk.drain();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: _sampleOptions,
          ),
          textScale: 1.8,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(controller.state.phase, WorkoutTimezoneSettingsPhase.uncertain);
      final reconcileReload = find.byKey(
        WorkoutTimezoneSettingsPanel.reloadButtonKey,
      );
      await tester.ensureVisible(reconcileReload);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(reconcileReload).height, greaterThanOrEqualTo(48));

      // Reconcile back to ready before keyboard and semantics action checks.
      gateway.writes = 0;
      await tester.runAsync(() async {
        await controller.reload();
        await sdk.drain();
      });
      await tester.pumpAndSettle();

      // Reset to standard viewport for keyboard and semantics action tests.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);

      await tester.pumpWidget(
        _wrap(
          WorkoutTimezoneSettingsPanel(
            controller: controller,
            timezoneOptions: _sampleOptions,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 2. Keyboard activation selects option and triggers explicit Save.
      final berlinFinder = find.byKey(
        WorkoutTimezoneSettingsPanel.optionKey('Europe/Berlin'),
      );
      await tester.ensureVisible(berlinFinder);
      await tester.pumpAndSettle();
      final berlinFocus = Focus.of(
        tester.element(
          find.descendant(of: berlinFinder, matching: find.byType(Row)),
        ),
      );
      berlinFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(controller.state.selection, 'Europe/Berlin');
      expect(gateway.writes, 0);

      final saveFilledFinder = find.descendant(
        of: find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey),
        matching: find.byType(FilledButton),
      );
      await tester.ensureVisible(saveFilledFinder);
      await tester.pumpAndSettle();
      final saveFocus = Focus.of(
        tester.element(
          find.descendant(of: saveFilledFinder, matching: find.byType(Text)),
        ),
      );
      saveFocus.requestFocus();
      await tester.pump();
      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await sdk.drain();
      });
      await tester.pumpAndSettle();
      expect(gateway.writes, 1);
      expect(controller.state.preference?.timezoneIana, 'Europe/Berlin');

      // 3. Real SemanticsAction.tap (enabled vs disabled during saving).
      final semanticsHandle = tester.ensureSemantics();
      try {
        final utcFinder = find.byKey(
          WorkoutTimezoneSettingsPanel.optionKey('UTC'),
        );
        await tester.ensureVisible(utcFinder);
        await tester.pumpAndSettle();

        final utcNode = tester.getSemantics(utcFinder);
        expect(
          utcNode.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );
        utcNode.owner!.performAction(utcNode.id, SemanticsAction.tap);
        await tester.pumpAndSettle();
        expect(controller.state.selection, 'UTC');

        final writeGate = Completer<void>();
        gateway.writeGate = writeGate;

        await tester.ensureVisible(saveFilledFinder);
        await tester.pumpAndSettle();
        final saveNodeEnabled = tester.getSemantics(saveFilledFinder);
        expect(
          saveNodeEnabled.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );
        await tester.runAsync(() async {
          saveNodeEnabled.owner!.performAction(
            saveNodeEnabled.id,
            SemanticsAction.tap,
          );
        });
        await tester.pump();

        expect(controller.state.phase, WorkoutTimezoneSettingsPhase.saving);
        expect(gateway.writes, 2);

        // While saving, option tile, Save button, and Reload button expose NO SemanticsAction.tap.
        final utcNodeSaving = tester.getSemantics(utcFinder);
        expect(
          utcNodeSaving.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );
        final saveNodeSaving = tester.getSemantics(saveFilledFinder);
        expect(
          saveNodeSaving.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );
        final reloadOutlinedFinder = find.descendant(
          of: find.byKey(WorkoutTimezoneSettingsPanel.reloadButtonKey),
          matching: find.byType(OutlinedButton),
        );
        final reloadNodeSaving = tester.getSemantics(reloadOutlinedFinder);
        expect(
          reloadNodeSaving.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );

        // Attempting semantics tap while disabled must not trigger extra reads/writes.
        final readsBeforeDisabledTap = gateway.reads;
        await tester.runAsync(() async {
          saveNodeSaving.owner!.performAction(
            saveNodeSaving.id,
            SemanticsAction.tap,
          );
          reloadNodeSaving.owner!.performAction(
            reloadNodeSaving.id,
            SemanticsAction.tap,
          );
        });
        await tester.pump();
        expect(gateway.writes, 2);
        expect(gateway.reads, readsBeforeDisabledTap);

        await tester.runAsync(() async {
          writeGate.complete();
          await sdk.drain();
        });
        await tester.pumpAndSettle();
        expect(controller.state.phase, WorkoutTimezoneSettingsPhase.ready);
        expect(controller.state.preference?.timezoneIana, 'UTC');
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}
