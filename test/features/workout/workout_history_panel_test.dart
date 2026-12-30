import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/domain/workout_summary.dart';
import 'package:noura/features/workout/presentation/widgets/workout_history_panel.dart';

void main() {
  Widget wrap(Widget child, {double textScale = 1.0}) {
    return MaterialApp(
      theme: NouraTheme.light,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  WorkoutSession makeSession({
    required String id,
    required String date,
    required List<WorkoutExercise> exercises,
    String ownerId = 'owner-a',
  }) {
    return WorkoutSession(
      id: id,
      ownerId: ownerId,
      date: WorkoutDate.parse(date),
      timezoneIana: 'Asia/Ho_Chi_Minh',
      createdAt: DateTime.utc(2026, 12, 2, 10),
      status: WorkoutStatus.completed,
      exercises: exercises,
    );
  }

  WorkoutSession mixedFixtureSession() {
    return makeSession(
      id: 'sess-mixed',
      date: '2026-12-02',
      exercises: [
        WorkoutExercise(
          entryId: 'entry-a',
          exerciseId: 'ex-a',
          displayName: 'Đẩy ngực với thanh đòn',
          basisId: 'ex-a-basis-v1',
          side: WorkoutSide.bilateral,
          mode: WorkoutLoadMode.externalTotal,
          sets: [
            WorkoutSet(
              id: 'a-warm',
              kind: WorkoutSetKind.warmup,
              performed: true,
              reps: 10,
              load: WorkoutLoad.parse('20'),
            ),
            WorkoutSet(
              id: 'a-1',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 8,
              load: WorkoutLoad.parse('80'),
            ),
            WorkoutSet(
              id: 'a-2',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 10,
              load: WorkoutLoad.parse('80'),
            ),
            WorkoutSet(
              id: 'a-3',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 5,
              load: WorkoutLoad.parse('85'),
            ),
          ],
        ),
        WorkoutExercise(
          entryId: 'entry-b',
          exerciseId: 'ex-b',
          displayName: 'Kéo tạ đơn',
          basisId: 'ex-b-basis-v1',
          side: WorkoutSide.bilateral,
          mode: WorkoutLoadMode.externalTotal,
          sets: [
            WorkoutSet(
              id: 'b-1',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 10,
              load: WorkoutLoad.parse('20'),
            ),
            WorkoutSet(
              id: 'b-2',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 10,
              load: WorkoutLoad.parse('20'),
            ),
          ],
        ),
        WorkoutExercise(
          entryId: 'entry-bw',
          exerciseId: 'ex-pushup',
          displayName: 'Chống đẩy',
          basisId: 'bw-basis-v1',
          side: WorkoutSide.bilateral,
          mode: WorkoutLoadMode.repsOnly,
          sets: [
            WorkoutSet(
              id: 'bw-1',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 12,
            ),
            WorkoutSet(
              id: 'bw-2',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 10,
            ),
          ],
        ),
      ],
    );
  }

  testWidgets('PR takes its name from the entry containing the winning set', (
    tester,
  ) async {
    WorkoutExercise entry(String name, int reps) => WorkoutExercise(
      entryId: 'entry-$reps',
      exerciseId: 'same-exercise',
      displayName: name,
      basisId: 'reps',
      side: WorkoutSide.bilateral,
      mode: WorkoutLoadMode.repsOnly,
      sets: [
        WorkoutSet(
          id: 's-$reps',
          kind: WorkoutSetKind.working,
          performed: true,
          reps: reps,
        ),
      ],
    );
    final session = makeSession(
      id: 'same-key',
      date: '2026-12-02',
      exercises: [entry('Tên trước', 5), entry('Tên lúc lập kỷ lục', 10)],
    );
    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.ready,
            scope: WorkoutHistoryScope(),
            sessions: [session],
            summary: WorkoutSummary.calculate(
              ownerId: 'owner-a',
              sessions: [session],
            ),
          ),
          exerciseLabels: const {},
          onRetry: () {},
          onOpenSession: (_) {},
        ),
      ),
    );
    final card = find.byKey(
      WorkoutHistoryPanel.prCardKey(session.exercises.first.key),
    );
    expect(
      find.descendant(
        of: card,
        matching: find.textContaining('Tên lúc lập kỷ lục'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('locked, unavailable, loading and failed hide stale data', (
    tester,
  ) async {
    final session = mixedFixtureSession();
    final staleSummary = WorkoutSummary.calculate(
      ownerId: 'owner-a',
      sessions: [session],
    );
    var retryCount = 0;

    // 1. Locked phase (even if synthetic stale sessions/summary are attached).
    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.locked,
            scope: WorkoutHistoryScope(),
            sessions: [session],
            summary: staleSummary,
          ),
          exerciseLabels: const {},
          onRetry: () => retryCount++,
          onOpenSession: (_) {},
        ),
      ),
    );
    expect(find.byKey(WorkoutHistoryPanel.lockedKey), findsOneWidget);
    expect(find.textContaining('Đăng nhập'), findsOneWidget);
    expect(find.byKey(WorkoutHistoryPanel.summaryCardKey), findsNothing);
    expect(
      find.byKey(WorkoutHistoryPanel.sessionCardKey('sess-mixed')),
      findsNothing,
    );

    // 2. Unavailable phase shows supplied message and hides stale data.
    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.unavailable,
            scope: WorkoutHistoryScope(),
            sessions: [session],
            summary: staleSummary,
            message: 'Chưa kết nối nguồn lịch sử tập luyện.',
          ),
          exerciseLabels: const {},
          onRetry: () => retryCount++,
          onOpenSession: (_) {},
        ),
      ),
    );
    expect(find.byKey(WorkoutHistoryPanel.unavailableKey), findsOneWidget);
    expect(find.text('Chưa kết nối nguồn lịch sử tập luyện.'), findsOneWidget);
    expect(find.byKey(WorkoutHistoryPanel.summaryCardKey), findsNothing);
    expect(find.textContaining('2.265,00'), findsNothing);

    // 3. Partial loading shows receivedSessions count but suppresses PR/rows.
    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.loading,
            scope: WorkoutHistoryScope(),
            sessions: [session],
            summary: staleSummary,
            receivedSessions: 12,
          ),
          exerciseLabels: const {},
          onRetry: () => retryCount++,
          onOpenSession: (_) {},
        ),
      ),
    );
    expect(find.byKey(WorkoutHistoryPanel.loadingKey), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('12 buổi tập'), findsOneWidget);
    expect(find.byKey(WorkoutHistoryPanel.summaryCardKey), findsNothing);
    expect(find.textContaining('2.265,00'), findsNothing);
    expect(
      find.byKey(WorkoutHistoryPanel.sessionCardKey('sess-mixed')),
      findsNothing,
    );

    // 4. Failed phase renders message, hides stale rows, retry fires once.
    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.failed,
            scope: WorkoutHistoryScope(),
            sessions: [session],
            summary: staleSummary,
            message: 'Lịch sử vượt giới hạn tải an toàn.',
          ),
          exerciseLabels: const {},
          onRetry: () => retryCount++,
          onOpenSession: (_) {},
        ),
      ),
    );
    expect(find.byKey(WorkoutHistoryPanel.failedKey), findsOneWidget);
    expect(find.text('Lịch sử vượt giới hạn tải an toàn.'), findsOneWidget);
    expect(find.byKey(WorkoutHistoryPanel.summaryCardKey), findsNothing);
    expect(find.byKey(WorkoutHistoryPanel.emptyKey), findsNothing);
    await tester.tap(find.byKey(WorkoutHistoryPanel.retryButtonKey));
    await tester.pump();
    expect(retryCount, 1);
  });

  testWidgets('ready empty distinguishes no sessions from loading and failed', (
    tester,
  ) async {
    final emptySummary = WorkoutSummary.calculate(
      ownerId: 'owner-a',
      sessions: const [],
    );

    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.ready,
            scope: WorkoutHistoryScope(),
            sessions: const [],
            summary: emptySummary,
          ),
          exerciseLabels: const {},
          onRetry: () {},
          onOpenSession: (_) {},
        ),
      ),
    );

    expect(find.byKey(WorkoutHistoryPanel.emptyKey), findsOneWidget);
    expect(find.text('Chưa có buổi tập hoàn thành'), findsOneWidget);
    expect(find.byKey(WorkoutHistoryPanel.loadingKey), findsNothing);
    expect(find.byKey(WorkoutHistoryPanel.failedKey), findsNothing);
    expect(find.byKey(WorkoutHistoryPanel.retryButtonKey), findsNothing);
    expect(find.byKey(WorkoutHistoryPanel.summaryCardKey), findsNothing);
  });

  testWidgets('ready missing summary renders disabled placeholder, no totals', (
    tester,
  ) async {
    final session = mixedFixtureSession();

    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.ready,
            scope: WorkoutHistoryScope(),
            sessions: [session],
            summary: null,
          ),
          exerciseLabels: const {},
          onRetry: () {},
          onOpenSession: (_) {},
        ),
      ),
    );

    expect(find.byKey(WorkoutHistoryPanel.missingSummaryKey), findsOneWidget);
    expect(find.textContaining('Thiếu dữ liệu tổng hợp'), findsOneWidget);
    expect(find.byKey(WorkoutHistoryPanel.summaryCardKey), findsNothing);
    expect(
      find.byKey(WorkoutHistoryPanel.sessionCardKey('sess-mixed')),
      findsNothing,
    );
    expect(find.textContaining('0 kg·lần'), findsNothing);
  });

  testWidgets('date range and exercise ID scope never labels PR as all-time', (
    tester,
  ) async {
    final session = mixedFixtureSession();
    final scope = WorkoutHistoryScope(
      from: WorkoutDate.parse('2026-12-02'),
      to: WorkoutDate.parse('2026-12-03'),
      exerciseId: 'ex-a',
    );
    final summary = WorkoutSummary.calculate(
      ownerId: 'owner-a',
      sessions: [session],
      from: scope.from,
      to: scope.to,
      exerciseId: scope.exerciseId,
    );

    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.ready,
            scope: scope,
            sessions: [session],
            summary: summary,
          ),
          exerciseLabels: {
            session.exercises.first.key: 'Đẩy ngực với thanh đòn',
          },
          onRetry: () {},
          onOpenSession: (_) {},
        ),
      ),
    );

    expect(find.text('Hiệp chính'), findsWidgets);
    expect(find.text('Working Sets'), findsNothing);
    expect(find.text('Chỉ buổi tập đã hoàn thành'), findsOneWidget);
    expect(
      find.text('Từ 02/12/2026 đến 03/12/2026 (bao gồm hai ngày biên)'),
      findsOneWidget,
    );
    expect(find.text('Đang lọc • Đẩy ngực với thanh đòn'), findsOneWidget);
    expect(find.textContaining('ex-a'), findsNothing);
    expect(find.text('Kỷ lục trong khoảng đã chọn'), findsOneWidget);
    expect(find.text('85,00 kg × 5 lần'), findsOneWidget);
    // Must never label a date-range PR as all-time.
    expect(find.textContaining('Toàn bộ lịch sử'), findsNothing);
    expect(find.textContaining('toàn bộ lịch sử'), findsNothing);
  });

  testWidgets('renders reps-only N/A and mixed loaded/reps-only coverage', (
    tester,
  ) async {
    // 1. Pure reps-only session: external volume is N/A, PR is reps only.
    final bwOnlySession = makeSession(
      id: 'sess-bw-only',
      date: '2026-12-01',
      exercises: [
        WorkoutExercise(
          entryId: 'e-bw',
          exerciseId: 'ex-pushup',
          displayName: 'Chống đẩy',
          basisId: 'bw-floor-v1',
          side: WorkoutSide.bilateral,
          mode: WorkoutLoadMode.repsOnly,
          sets: [
            WorkoutSet(
              id: 'bw-s1',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 15,
            ),
            WorkoutSet(
              id: 'bw-s2',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 12,
            ),
          ],
        ),
      ],
    );
    final bwSummary = WorkoutSummary.calculate(
      ownerId: 'owner-a',
      sessions: [bwOnlySession],
    );

    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.ready,
            scope: WorkoutHistoryScope(),
            sessions: [bwOnlySession],
            summary: bwSummary,
          ),
          exerciseLabels: {bwOnlySession.exercises.first.key: 'Chống đẩy'},
          onRetry: () {},
          onOpenSession: (_) {},
        ),
      ),
    );

    await tester.tap(find.text('Khối lượng tạ'));
    await tester.pumpAndSettle();
    expect(find.text('Không áp dụng'), findsOneWidget);
    expect(find.text('15 lần'), findsOneWidget);
    expect(
      find.textContaining('0 hiệp có tải ngoài • 2 hiệp tự trọng'),
      findsOneWidget,
    );
    expect(find.textContaining('0,00 kg·lần'), findsNothing);

    // 2. Mixed session: 5 loaded + 2 reps-only = 7 working sets, 2.265,00 kg·lần.
    final mixed = mixedFixtureSession();
    final mixedSummary = WorkoutSummary.calculate(
      ownerId: 'owner-a',
      sessions: [mixed],
    );

    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.ready,
            scope: WorkoutHistoryScope(),
            sessions: [mixed],
            summary: mixedSummary,
          ),
          exerciseLabels: {
            mixed.exercises[0].key: 'Đẩy ngực với thanh đòn',
            mixed.exercises[1].key: 'Kéo tạ đơn',
            mixed.exercises[2].key: 'Chống đẩy',
          },
          onRetry: () {},
          onOpenSession: (_) {},
        ),
      ),
    );

    if (find.textContaining('5 hiệp có tải ngoài').evaluate().isEmpty) {
      await tester.tap(find.text('Khối lượng tạ'));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Thêm 1 kỷ lục'));
    await tester.tap(find.text('Thêm 1 kỷ lục'));
    await tester.pumpAndSettle();
    expect(find.text('7'), findsOneWidget);
    expect(find.text('2.265,00 kg·lần'), findsOneWidget);
    expect(
      find.textContaining('5 hiệp có tải ngoài • 2 hiệp tự trọng'),
      findsOneWidget,
    );
    expect(find.text('85,00 kg × 5 lần'), findsOneWidget);
    expect(find.text('12 lần'), findsOneWidget);
  });

  testWidgets(
    'keeps duplicate display labels separate by grouping key and uses historical labels without IDs',
    (tester) async {
      final session = makeSession(
        id: 'sess-dup',
        date: '2026-12-02',
        exercises: [
          WorkoutExercise(
            entryId: 'e-left',
            exerciseId: 'ex-row',
            displayName: 'Kéo tạ đơn một bên',
            basisId: 'db-single-v1',
            side: WorkoutSide.left,
            mode: WorkoutLoadMode.externalTotal,
            sets: [
              WorkoutSet(
                id: 'l-1',
                kind: WorkoutSetKind.working,
                performed: true,
                reps: 10,
                load: WorkoutLoad.parse('24'),
              ),
            ],
          ),
          WorkoutExercise(
            entryId: 'e-right',
            exerciseId: 'ex-row',
            displayName: 'Kéo tạ đơn một bên',
            basisId: 'db-single-v1',
            side: WorkoutSide.right,
            mode: WorkoutLoadMode.externalTotal,
            sets: [
              WorkoutSet(
                id: 'r-1',
                kind: WorkoutSetKind.working,
                performed: true,
                reps: 12,
                load: WorkoutLoad.parse('22'),
              ),
            ],
          ),
          WorkoutExercise(
            entryId: 'e-nolabel',
            exerciseId: 'ex-unlabeled-id',
            displayName: 'Bài chưa gắn nhãn',
            basisId: 'machine-v2',
            side: WorkoutSide.bilateral,
            mode: WorkoutLoadMode.externalTotal,
            sets: [
              WorkoutSet(
                id: 'u-1',
                kind: WorkoutSetKind.working,
                performed: true,
                reps: 8,
                load: WorkoutLoad.parse('50'),
              ),
            ],
          ),
        ],
      );
      final summary = WorkoutSummary.calculate(
        ownerId: 'owner-a',
        sessions: [session],
      );
      final leftKey = session.exercises[0].key;
      final rightKey = session.exercises[1].key;
      final unlabeledKey = session.exercises[2].key;

      await tester.pumpWidget(
        wrap(
          WorkoutHistoryPanel(
            state: WorkoutHistoryState(
              phase: WorkoutHistoryPhase.ready,
              scope: WorkoutHistoryScope(),
              sessions: [session],
              summary: summary,
            ),
            exerciseLabels: {
              leftKey: 'Kéo tạ đơn một bên',
              rightKey: 'Kéo tạ đơn một bên',
              // unlabeledKey intentionally omitted to verify historical name fallback.
            },
            onRetry: () {},
            onOpenSession: (_) {},
          ),
        ),
      );

      await tester.ensureVisible(find.text('Thêm 1 kỷ lục'));
      await tester.tap(find.text('Thêm 1 kỷ lục'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutHistoryPanel.prCardKey(leftKey)),
        findsOneWidget,
      );
      expect(
        find.byKey(WorkoutHistoryPanel.prCardKey(rightKey)),
        findsOneWidget,
      );
      expect(
        find.byKey(WorkoutHistoryPanel.prCardKey(unlabeledKey)),
        findsOneWidget,
      );
      expect(find.text('Kéo tạ đơn một bên'), findsNWidgets(2));
      expect(find.text('Trái'), findsOneWidget);
      expect(find.text('Phải'), findsOneWidget);
      expect(find.text('24,00 kg × 10 lần'), findsOneWidget);
      expect(find.text('22,00 kg × 12 lần'), findsOneWidget);
      expect(find.text('Bài chưa gắn nhãn'), findsOneWidget);
      expect(find.textContaining('ex-unlabeled-id'), findsNothing);
      expect(find.textContaining('machine-v2'), findsNothing);
    },
  );

  testWidgets('preserves supplied session order and emits stable session ID', (
    tester,
  ) async {
    final older = makeSession(
      id: 'sess-first-supplied',
      date: '2026-11-20',
      exercises: [
        WorkoutExercise(
          entryId: 'e-1',
          exerciseId: 'ex-a',
          displayName: 'Đẩy ngực',
          basisId: 'basis-1',
          side: WorkoutSide.bilateral,
          mode: WorkoutLoadMode.externalTotal,
          sets: [
            WorkoutSet(
              id: 's-1',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 8,
              load: WorkoutLoad.parse('60'),
            ),
          ],
        ),
      ],
    );
    final newer = makeSession(
      id: 'sess-second-supplied',
      date: '2026-12-02',
      exercises: [
        WorkoutExercise(
          entryId: 'e-2',
          exerciseId: 'ex-a',
          displayName: 'Đẩy ngực',
          basisId: 'basis-1',
          side: WorkoutSide.bilateral,
          mode: WorkoutLoadMode.externalTotal,
          sets: [
            WorkoutSet(
              id: 's-2',
              kind: WorkoutSetKind.working,
              performed: true,
              reps: 8,
              load: WorkoutLoad.parse('70'),
            ),
          ],
        ),
      ],
    );
    final summary = WorkoutSummary.calculate(
      ownerId: 'owner-a',
      sessions: [older, newer],
    );
    final opened = <String>[];

    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.ready,
            scope: WorkoutHistoryScope(),
            // Intentionally older before newer to prove no client re-sorting.
            sessions: [older, newer],
            summary: summary,
          ),
          exerciseLabels: const {},
          onRetry: () {},
          onOpenSession: opened.add,
        ),
      ),
    );

    final firstFinder = find.byKey(
      WorkoutHistoryPanel.sessionCardKey('sess-first-supplied'),
    );
    final secondFinder = find.byKey(
      WorkoutHistoryPanel.sessionCardKey('sess-second-supplied'),
    );
    expect(
      tester.getTopLeft(firstFinder).dy,
      lessThan(tester.getTopLeft(secondFinder).dy),
    );

    await tester.ensureVisible(secondFinder);
    await tester.tap(secondFinder);
    await tester.pump();
    expect(opened, ['sess-second-supplied']);
  });

  testWidgets('enabled=false locks both retry and session open actions', (
    tester,
  ) async {
    var retryCount = 0;
    final opened = <String>[];
    final session = mixedFixtureSession();
    final summary = WorkoutSummary.calculate(
      ownerId: 'owner-a',
      sessions: [session],
    );

    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.failed,
            scope: WorkoutHistoryScope(),
            message: 'Lỗi tải.',
          ),
          exerciseLabels: const {},
          enabled: false,
          onRetry: () => retryCount++,
          onOpenSession: opened.add,
        ),
      ),
    );
    await tester.tap(find.byKey(WorkoutHistoryPanel.retryButtonKey));
    await tester.pump();
    expect(retryCount, 0);

    await tester.pumpWidget(
      wrap(
        WorkoutHistoryPanel(
          state: WorkoutHistoryState(
            phase: WorkoutHistoryPhase.ready,
            scope: WorkoutHistoryScope(),
            sessions: [session],
            summary: summary,
          ),
          exerciseLabels: const {},
          enabled: false,
          onRetry: () => retryCount++,
          onOpenSession: opened.add,
        ),
      ),
    );
    final sessionFinder = find.byKey(
      WorkoutHistoryPanel.sessionCardKey('sess-mixed'),
    );
    await tester.ensureVisible(sessionFinder);
    await tester.tap(sessionFinder);
    await tester.pump();
    expect(opened, isEmpty);
  });

  testWidgets(
    'supports 320/390 widths, 1.8 text scale and 48px touch targets',
    (tester) async {
      final session = mixedFixtureSession();
      final summary = WorkoutSummary.calculate(
        ownerId: 'owner-a',
        sessions: [session],
      );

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
          wrap(
            WorkoutHistoryPanel(
              state: WorkoutHistoryState(
                phase: WorkoutHistoryPhase.ready,
                scope: WorkoutHistoryScope(
                  from: WorkoutDate.parse('2026-12-01'),
                  to: WorkoutDate.parse('2026-12-03'),
                  exerciseId: 'ex-a',
                ),
                sessions: [session],
                summary: summary,
              ),
              exerciseLabels: {
                session.exercises[0].key:
                    'Đẩy ngực với thanh đòn chuẩn dài cho màn nhỏ',
              },
              onRetry: () {},
              onOpenSession: (_) {},
            ),
            textScale: scenario.scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final sessionFinder = find.byKey(
          WorkoutHistoryPanel.sessionCardKey('sess-mixed'),
        );
        await tester.ensureVisible(sessionFinder);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(sessionFinder).height, greaterThanOrEqualTo(48));

        // Also check failed phase retry button target at this viewport/scale.
        await tester.pumpWidget(
          wrap(
            WorkoutHistoryPanel(
              state: WorkoutHistoryState(
                phase: WorkoutHistoryPhase.failed,
                scope: WorkoutHistoryScope(),
                message: 'Chưa tải được lịch sử đầy đủ. Hãy thử tải lại.',
              ),
              exerciseLabels: const {},
              onRetry: () {},
              onOpenSession: (_) {},
            ),
            textScale: scenario.scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final retryFinder = find.byKey(WorkoutHistoryPanel.retryButtonKey);
        expect(tester.getSize(retryFinder).height, greaterThanOrEqualTo(48));
      }
    },
  );

  testWidgets('exposes real SemanticsAction.tap for open and retry controls', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      final session = mixedFixtureSession();
      final summary = WorkoutSummary.calculate(
        ownerId: 'owner-a',
        sessions: [session],
      );
      final opened = <String>[];
      var retryCount = 0;

      for (final enabled in [true, false]) {
        await tester.pumpWidget(
          wrap(
            WorkoutHistoryPanel(
              state: WorkoutHistoryState(
                phase: WorkoutHistoryPhase.ready,
                scope: WorkoutHistoryScope(),
                sessions: [session],
                summary: summary,
              ),
              exerciseLabels: const {},
              enabled: enabled,
              onRetry: () {},
              onOpenSession: opened.add,
            ),
          ),
        );
        final sessionSemantics = tester.getSemantics(
          find.byKey(WorkoutHistoryPanel.sessionCardKey('sess-mixed')),
        );
        expect(sessionSemantics.label, contains('02/12/2026'));
        expect(sessionSemantics.label, isNot(contains('sess-mixed')));
        expect(sessionSemantics.label, contains('3 bài tập'));
        expect(
          sessionSemantics.getSemanticsData().hasAction(SemanticsAction.tap),
          enabled,
        );
        if (enabled) {
          sessionSemantics.owner!.performAction(
            sessionSemantics.id,
            SemanticsAction.tap,
          );
          await tester.pump();
        }

        await tester.pumpWidget(
          wrap(
            WorkoutHistoryPanel(
              state: WorkoutHistoryState(
                phase: WorkoutHistoryPhase.failed,
                scope: WorkoutHistoryScope(),
                message: 'Lỗi tải.',
              ),
              exerciseLabels: const {},
              enabled: enabled,
              onRetry: () => retryCount++,
              onOpenSession: (_) {},
            ),
          ),
        );
        final retrySemantics = tester.getSemantics(
          find.descendant(
            of: find.byKey(WorkoutHistoryPanel.retryButtonKey),
            matching: find.byType(OutlinedButton),
          ),
        );
        expect(
          retrySemantics.getSemanticsData().hasAction(SemanticsAction.tap),
          enabled,
        );
        if (enabled) {
          retrySemantics.owner!.performAction(
            retrySemantics.id,
            SemanticsAction.tap,
          );
          await tester.pump();
        }
      }

      expect(opened, ['sess-mixed']);
      expect(retryCount, 1);
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
    'distinct valid IDs containing hyphens retain separate PR cards',
    (tester) async {
      final identities = [(id: 'a-b', basis: 'c'), (id: 'a', basis: 'b-c')];
      final session = makeSession(
        id: 'hyphen-ids',
        date: '2026-12-03',
        exercises: [
          for (var i = 0; i < identities.length; i++)
            WorkoutExercise(
              entryId: 'entry-$i',
              exerciseId: identities[i].id,
              displayName: 'Same label',
              basisId: identities[i].basis,
              side: WorkoutSide.bilateral,
              mode: WorkoutLoadMode.externalTotal,
              sets: [
                WorkoutSet(
                  id: 'set-$i',
                  kind: WorkoutSetKind.working,
                  performed: true,
                  reps: 5,
                  load: WorkoutLoad.parse(i == 0 ? '40' : '60'),
                ),
              ],
            ),
        ],
      );
      await tester.pumpWidget(
        wrap(
          WorkoutHistoryPanel(
            state: WorkoutHistoryState(
              phase: WorkoutHistoryPhase.ready,
              scope: WorkoutHistoryScope(),
              sessions: [session],
              summary: WorkoutSummary.calculate(
                ownerId: 'owner-a',
                sessions: [session],
              ),
            ),
            exerciseLabels: const {},
            onRetry: () {},
            onOpenSession: (_) {},
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      for (final exercise in session.exercises) {
        expect(
          find.byKey(WorkoutHistoryPanel.prCardKey(exercise.key)),
          findsOneWidget,
        );
      }
      expect(find.text('40,00 kg × 5 lần'), findsOneWidget);
      expect(find.text('60,00 kg × 5 lần'), findsOneWidget);
    },
  );
}
