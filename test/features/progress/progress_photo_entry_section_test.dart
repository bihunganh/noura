import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_entry_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/data/progress_native_photo_picker.dart';
import 'package:noura/features/progress/data/progress_photo_upload_runtime.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_journal.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_photo_entry_section.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_native_photo_picker_test.dart'
    show entryTestJpeg, entryTestSelection;
import 'progress_photo_entry_controller_test.dart' show EntryTestPicker;
import 'progress_photo_upload_gateway_test.dart'
    show PhotoCredentials, PhotoHttp;
import 'progress_sdk_fixtures.dart';

final _testRange = ProgressRange(
  ProgressDate.parse('2026-12-01'),
  ProgressDate.parse('2026-12-31'),
);

final class _WidgetTestUpload implements ProgressPhotoEntryUpload {
  @override
  String get backend => 'http://127.0.0.1:8137';

  @override
  bool isEnabled = true;

  int submits = 0;
  int lookups = 0;
  int lastOriginalLength = 0;
  ProgressDate? submittedDate;
  ProgressPhotoUploadOutcome outcome = ProgressPhotoUploadOutcome.applied;
  Future<ProgressPhotoUploadResult> Function(ProgressSessionScope)? onSubmit;
  Future<ProgressPhotoUploadResult?> Function(ProgressSessionScope)? onLookup;

  ProgressPhotoUploadResult result(ProgressSessionScope scope) =>
      ProgressPhotoUploadResult(
        backend: backend,
        ownerId: scope.ownerId,
        photoId: sdkRow,
        outcome: outcome,
        version: outcome == ProgressPhotoUploadOutcome.applied ? 3 : null,
      );

  @override
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope scope, {
    required ProgressDate date,
    required String timezone,
    required int preferenceVersion,
    required Uint8List original,
  }) async {
    submits++;
    submittedDate = date;
    lastOriginalLength = original.length;
    return onSubmit == null ? result(scope) : await onSubmit!(scope);
  }

  @override
  Future<ProgressPhotoUploadResult?> reconcile(
    ProgressSessionScope scope,
  ) async {
    lookups++;
    return onLookup == null ? result(scope) : await onLookup!(scope);
  }
}

/// Runs real file-backed [SdkProgressPhotoEntryUpload] (real SQLite journal)
/// inside [realZone] so sqflite_common_ffi I/O never deadlocks Flutter's
/// FakeAsync widget test zone, without any sleeps or timers.
final class _RealZonePhotoUpload implements ProgressPhotoEntryUpload {
  _RealZonePhotoUpload(this.inner, this.realZone);

  final ProgressPhotoEntryUpload inner;
  final Zone realZone;
  Completer<void>? _nextIo;

  Future<void> expectIo() {
    final c = realZone.run(Completer<void>.new);
    _nextIo = c;
    return c.future;
  }

  @override
  String get backend => inner.backend;

  @override
  bool get isEnabled => inner.isEnabled;

  Future<T> _run<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    realZone.run(() {
      action().then(
        (value) {
          completer.complete(value);
          final io = _nextIo;
          _nextIo = null;
          if (io != null && !io.isCompleted) io.complete();
        },
        onError: (Object error, StackTrace stack) {
          completer.completeError(error, stack);
          final io = _nextIo;
          _nextIo = null;
          if (io != null && !io.isCompleted) io.complete();
        },
      );
    });
    return completer.future;
  }

  @override
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope scope, {
    required ProgressDate date,
    required String timezone,
    required int preferenceVersion,
    required Uint8List original,
  }) => _run(
    () => inner.submit(
      scope,
      date: date,
      timezone: timezone,
      preferenceVersion: preferenceVersion,
      original: original,
    ),
  );

  @override
  Future<ProgressPhotoUploadResult?> reconcile(ProgressSessionScope scope) =>
      _run(() => inner.reconcile(scope));
}

Widget _wrapSection(
  ProgressPhotoEntryController controller, {
  double width = 390,
  double height = 844,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: NouraTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, height),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SizedBox(
          width: width,
          height: height,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ProgressPhotoEntrySection(controller: controller),
          ),
        ),
      ),
    ),
  );
}

void main() {
  late ProductGateway reader;
  late ProgressController progress;
  late EntryTestPicker picker;
  late _WidgetTestUpload upload;
  late ProgressSessionScope scopeA;
  ProgressSessionScope? activeScope;
  late bool scopeACurrent;
  late int calendarCalls;
  Future<ProgressCalendar?> Function(ProgressSessionScope)? calendarOverride;

  ProgressPhotoEntryController makeEntry({
    ProgressController? targetProgress,
    EntryTestPicker? targetPicker,
    ProgressPhotoEntryUpload? targetUpload,
    ProgressSessionScope? Function()? scopeProvider,
    bool production = false,
  }) {
    Future<ProgressCalendar?> calendarFor(ProgressSessionScope s) async {
      calendarCalls++;
      return calendarOverride == null
          ? reader.calendar(s)
          : await calendarOverride!(s);
    }

    if (production) {
      return ProgressPhotoEntryController(
        progress: targetProgress ?? progress,
        picker: targetPicker ?? picker,
        upload: targetUpload ?? upload,
        currentScope: scopeProvider ?? () => activeScope,
        calendarFor: calendarFor,
        clock: () => reader.now,
      );
    }
    return ProgressPhotoEntryController.forTesting(
      progress: targetProgress ?? progress,
      picker: targetPicker ?? picker,
      upload: targetUpload ?? upload,
      currentScope: scopeProvider ?? () => activeScope,
      calendarFor: calendarFor,
      clock: () => reader.now,
    );
  }

  ProgressController makeProgress() => ProgressController(
    gateway: reader,
    initialRange: _testRange,
    idFactory: () => sdkRow,
    clock: () => reader.now,
  );

  late List<ProgressPickedPhoto> createdPhotos;

  Future<ProgressPickedPhoto> decodeRealPhoto(WidgetTester tester) async {
    final photo = (await tester.runAsync(entryTestSelection))!;
    createdPhotos.add(photo);
    return photo;
  }

  Future<void> armNextPhoto(
    WidgetTester tester, [
    EntryTestPicker? target,
  ]) async {
    final photo = await decodeRealPhoto(tester);
    (target ?? picker).next = () async => photo;
  }

  late bool progressDisposed;

  void disposeProgressOnce() {
    if (!progressDisposed) {
      progressDisposed = true;
      progress.dispose();
    }
  }

  setUp(() async {
    createdPhotos = <ProgressPickedPhoto>[];
    progressDisposed = false;
    reader = ProductGateway();
    scopeACurrent = true;
    scopeA = ProgressSessionScope(
      ownerId: sdkOwner,
      isCurrent: () => scopeACurrent,
    );
    activeScope = scopeA;
    picker = EntryTestPicker();
    upload = _WidgetTestUpload();
    calendarCalls = 0;
    calendarOverride = null;
    progress = makeProgress();
    await progress.bind(scopeA);
  });

  tearDown(() {
    for (final p in createdPhotos) {
      if (!p.isDisposed) p.dispose();
    }
    picker.dispose();
    disposeProgressOnce();
  });

  group('Closed gate and explicit pick/preview/cancel/confirm flow', () {
    testWidgets(
      'closed default gate displays the photo-specific restriction, omits actions, and triggers zero callbacks',
      (tester) async {
        final entry = makeEntry(production: true);
        try {
          await tester.pumpWidget(_wrapSection(entry));
          await tester.pumpAndSettle();

          expect(
            find.byKey(ProgressPhotoEntrySection.closedGateKey),
            findsOneWidget,
          );
          expect(find.text('Hiện chưa thể thêm ảnh riêng tư.'), findsOneWidget);
          expect(find.textContaining('Tiến trình → So sánh'), findsOneWidget);
          expect(find.textContaining('Máy ảnh'), findsNothing);
          final guide = find.byKey(const Key('progress-photo-guide'));
          await tester.ensureVisible(guide);
          await tester.tap(guide);
          await tester.pumpAndSettle();
          expect(find.textContaining('Máy ảnh'), findsOneWidget);
          expect(find.textContaining('cùng góc'), findsOneWidget);
          expect(find.byType(RawImage), findsNothing);
          expect(find.text(entry.writeGateLabel), findsNothing);
          expect(
            find.byKey(ProgressPhotoEntrySection.dateFieldKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoEntrySection.pickButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoEntrySection.cancelPreviewButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
            findsNothing,
          );
          expect(
            [calendarCalls, picker.picks, upload.submits, upload.lookups],
            [0, 0, 0, 0],
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
          disposeProgressOnce();
        }
      },
    );

    testWidgets(
      'explicit pick renders RawImage clone with Chưa lưu and normalization label; '
      'cancel revokes preview and clone; explicit confirm saves once',
      (tester) async {
        final entry = makeEntry();
        try {
          PaintingBinding.instance.imageCache.clear();
          await tester.pumpWidget(_wrapSection(entry));
          await tester.pumpAndSettle();

          // No auto actions on mount/rebuild
          expect(
            [calendarCalls, picker.picks, upload.submits, upload.lookups],
            [0, 0, 0, 0],
          );

          // Explicit pick uses account-calendar default date (2026-12-06)
          await armNextPhoto(tester);
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();

          expect([calendarCalls, picker.picks, upload.submits], [1, 1, 0]);
          expect(
            find.byKey(ProgressPhotoEntrySection.previewCardKey),
            findsOneWidget,
          );
          expect(find.text('Chưa lưu'), findsOneWidget);
          expect(find.text('Ngày lưu vào nhật ký: 06/12/2026'), findsOneWidget);
          expect(find.textContaining('UTC'), findsOneWidget);
          expect(
            find.byKey(ProgressPhotoEntrySection.normalizationNoticeKey),
            findsOneWidget,
          );
          expect(find.textContaining('tối đa 3 ảnh/ngày'), findsOneWidget);
          expect(
            find.textContaining('Ảnh gốc và thông tin kèm ảnh'),
            findsOneWidget,
          );
          expect(find.textContaining('EXIF'), findsNothing);
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.techInfoButtonKey),
          );
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.techInfoButtonKey),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('JPEG ≤ 5 MiB'), findsOneWidget);
          expect(
            find.textContaining('không bảo đảm chuẩn hóa phía máy chủ'),
            findsOneWidget,
          );
          expect(
            find.textContaining('không cam kết xóa vĩnh viễn ảnh gốc'),
            findsOneWidget,
          );
          expect(find.textContaining('EXIF'), findsOneWidget);

          final rawImage = tester.widget<RawImage>(
            find.byKey(ProgressPhotoEntrySection.previewImageKey),
          );
          final firstClone = rawImage.image!;
          expect(firstClone.debugDisposed, isFalse);
          expect(find.byType(Image), findsNothing);
          expect(PaintingBinding.instance.imageCache.currentSize, 0);

          final firstSelection = entry.state.preview!;
          final firstOriginal = firstSelection.original;

          // Explicit cancel ("Bỏ ảnh") revokes preview and disposes widget clone
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.cancelPreviewButtonKey),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.cancelPreviewButtonKey),
          );
          await tester.pumpAndSettle();

          expect(firstSelection.isDisposed, isTrue);
          expect(firstOriginal, everyElement(0));
          expect(firstClone.debugDisposed, isTrue);
          expect(
            find.byKey(ProgressPhotoEntrySection.previewCardKey),
            findsNothing,
          );
          expect(upload.submits, 0);

          // Pick again, then explicitly confirm -> saves once and disposes clone
          await armNextPhoto(tester);
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.pickButtonKey),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();

          final secondClone = tester
              .widget<RawImage>(
                find.byKey(ProgressPhotoEntrySection.previewImageKey),
              )
              .image!;
          expect(secondClone.debugDisposed, isFalse);

          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
          );
          await tester.pumpAndSettle();

          expect(upload.submits, 1);
          expect(upload.submittedDate!.value, '2026-12-06');
          expect(secondClone.debugDisposed, isTrue);
          expect(
            find.byKey(ProgressPhotoEntrySection.previewCardKey),
            findsNothing,
          );
          expect(find.text('Đã lưu ảnh riêng tư.'), findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
          disposeProgressOnce();
        }
      },
    );
  });

  group('ISO date input validation, date changes, and reset', () {
    testWidgets(
      'invalid date gives local bounded error, disables pick/confirm, revokes preview; '
      'valid changed date requires new photo and clears old saved banner; '
      'binding reset clears obsolete text and error',
      (tester) async {
        final entry = makeEntry();
        try {
          await tester.pumpWidget(_wrapSection(entry));
          await tester.pumpAndSettle();

          // Pick photo first -> preview on 2026-12-06
          await armNextPhoto(tester);
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();
          final preview1 = entry.state.preview!;
          expect(
            find.byKey(ProgressPhotoEntrySection.previewCardKey),
            findsOneWidget,
          );

          // Invalid date revokes preview locally (no submit/lookup), shows error, disables pick
          await tester.enterText(
            find.byKey(ProgressPhotoEntrySection.dateFieldKey),
            '2026-13-45',
          );
          await tester.pumpAndSettle();

          expect(preview1.isDisposed, isTrue);
          expect(
            find.byKey(ProgressPhotoEntrySection.previewCardKey),
            findsNothing,
          );
          expect(
            find.text('Ngày không hợp lệ. Nhập đúng định dạng YYYY-MM-DD.'),
            findsOneWidget,
          );
          final pickBtnFinder = find.descendant(
            of: find.byKey(ProgressPhotoEntrySection.pickButtonKey),
            matching: find.byType(FilledButton),
          );
          expect(tester.widget<FilledButton>(pickBtnFinder).onPressed, isNull);
          expect([upload.submits, upload.lookups], [0, 0]);

          // Enter valid changed date 2026-12-08 -> clears error, enables pick, requires new photo
          await tester.enterText(
            find.byKey(ProgressPhotoEntrySection.dateFieldKey),
            '2026-12-08',
          );
          await tester.pumpAndSettle();

          expect(entry.state.date!.value, '2026-12-08');
          expect(
            find.text('Ngày không hợp lệ. Nhập đúng định dạng YYYY-MM-DD.'),
            findsNothing,
          );
          expect(
            tester.widget<FilledButton>(pickBtnFinder).onPressed,
            isNotNull,
          );
          expect(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
            findsNothing,
          );

          // Pick and confirm for 2026-12-08 -> saves with exact date
          await armNextPhoto(tester);
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
          );
          await tester.pumpAndSettle();

          expect(upload.submits, 1);
          expect(upload.submittedDate!.value, '2026-12-08');
          expect(find.text('Đã lưu ảnh riêng tư.'), findsOneWidget);

          // Editing date after save clears old saved banner immediately (new form intent)
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.dateFieldKey),
          );
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(ProgressPhotoEntrySection.dateFieldKey),
            '2026-12-09',
          );
          await tester.pumpAndSettle();
          expect(find.text('Đã lưu ảnh riêng tư.'), findsNothing);
          expect(entry.state.date!.value, '2026-12-09');

          // Enter invalid text then trigger binding reset (reload) -> clears obsolete text & error
          await tester.enterText(
            find.byKey(ProgressPhotoEntrySection.dateFieldKey),
            'bad-date',
          );
          await tester.pumpAndSettle();
          expect(
            find.text('Ngày không hợp lệ. Nhập đúng định dạng YYYY-MM-DD.'),
            findsOneWidget,
          );

          await progress.reload();
          await tester.pumpAndSettle();

          final tf = tester.widget<TextField>(
            find.byKey(ProgressPhotoEntrySection.dateFieldKey),
          );
          expect(tf.controller!.text, isEmpty);
          expect(
            find.text('Ngày không hợp lệ. Nhập đúng định dạng YYYY-MM-DD.'),
            findsNothing,
          );
          expect(
            tester.widget<FilledButton>(pickBtnFinder).onPressed,
            isNotNull,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
          disposeProgressOnce();
        }
      },
    );
  });

  group('All phases, double tap, rebind, stale completions, and lifecycle', () {
    testWidgets(
      'covers picking/canceled/failed/submitting/pending/reconciling/saved phases '
      'and suppresses double taps via controller state only',
      (tester) async {
        final pickGate = Completer<ProgressPickedPhoto?>();
        final submitGate = Completer<ProgressPhotoUploadResult>();
        final reconcileGate = Completer<ProgressPhotoUploadResult?>();
        final entry = makeEntry();
        try {
          await tester.pumpWidget(_wrapSection(entry));
          await tester.pumpAndSettle();

          // 0. Reconcile returning null renders controller's neutral local-absence message
          upload.onLookup = (_) async => null;
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
          );
          await tester.pumpAndSettle();
          expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
          expect(
            find.text('Không có yêu cầu ảnh chờ trên máy.'),
            findsOneWidget,
          );
          expect(upload.lookups, 1);
          upload.onLookup = null;

          // 1. Picker canceled -> returns to idle cleanly
          picker.next = () async => null;
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();
          expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
          expect(
            find.byKey(ProgressPhotoEntrySection.previewCardKey),
            findsNothing,
          );

          // 2. Picker failure -> renders bounded controller message, never raw error
          picker.next = () async =>
              throw StateError('RAW_PRIVATE_SECRET_PATH_999');
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();
          expect(entry.state.phase, ProgressPhotoEntryPhase.failed);
          expect(
            find.byKey(ProgressPhotoEntrySection.statusMessageKey),
            findsOneWidget,
          );
          expect(find.textContaining('RAW_PRIVATE_SECRET'), findsNothing);

          // 3. Double tap on pick -> dispatches ONCE while picking
          picker.next = () => pickGate.future;
          final pickBtnFinder = find.descendant(
            of: find.byKey(ProgressPhotoEntrySection.pickButtonKey),
            matching: find.byType(FilledButton),
          );
          final pickBefore = picker.picks;
          final pickCb = tester.widget<FilledButton>(pickBtnFinder).onPressed!;
          pickCb();
          pickCb();
          await tester.pump();
          expect(picker.picks, pickBefore + 1);
          expect(entry.state.phase, ProgressPhotoEntryPhase.picking);
          expect(
            find.byKey(ProgressPhotoEntrySection.busyNoticeKey),
            findsOneWidget,
          );
          expect(tester.widget<FilledButton>(pickBtnFinder).onPressed, isNull);

          pickGate.complete(await decodeRealPhoto(tester));
          await tester.pumpAndSettle();
          expect(entry.state.phase, ProgressPhotoEntryPhase.preview);

          // 4. Double tap on confirm -> dispatches ONCE, omits Bỏ ảnh while submitting
          upload.onSubmit = (_) => submitGate.future;
          final confirmBtnFinder = find.descendant(
            of: find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
            matching: find.byType(FilledButton),
          );
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
          );
          await tester.pumpAndSettle();
          final confirmCb = tester
              .widget<FilledButton>(confirmBtnFinder)
              .onPressed!;
          confirmCb();
          confirmCb();
          await tester.pump();
          expect(upload.submits, 1);
          expect(upload.lastOriginalLength, greaterThan(0));
          expect(entry.state.phase, ProgressPhotoEntryPhase.submitting);
          expect(
            find.byKey(ProgressPhotoEntrySection.cancelPreviewButtonKey),
            findsNothing,
          );
          expect(
            tester.widget<FilledButton>(confirmBtnFinder).onPressed,
            isNull,
          );

          // Resolve confirm as unresolved -> pending phase disables pick, enables reconcile
          upload.outcome = ProgressPhotoUploadOutcome.unresolved;
          submitGate.complete(upload.result(scopeA));
          await tester.pumpAndSettle();
          expect(entry.state.phase, ProgressPhotoEntryPhase.pending);
          expect(tester.widget<FilledButton>(pickBtnFinder).onPressed, isNull);
          expect(
            find.byKey(ProgressPhotoEntrySection.cancelPreviewButtonKey),
            findsNothing,
          );

          // 5. Double tap on reconcile -> dispatches ONCE while reconciling
          upload.onLookup = (_) => reconcileGate.future;
          final reconcileBtnFinder = find.descendant(
            of: find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
            matching: find.byType(OutlinedButton),
          );
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
          );
          await tester.pumpAndSettle();
          final reconcileCb = tester
              .widget<OutlinedButton>(reconcileBtnFinder)
              .onPressed!;
          reconcileCb();
          reconcileCb();
          await tester.pump();
          expect(upload.lookups, 2);
          expect(entry.state.phase, ProgressPhotoEntryPhase.reconciling);
          expect(
            tester.widget<OutlinedButton>(reconcileBtnFinder).onPressed,
            isNull,
          );

          upload.outcome = ProgressPhotoUploadOutcome.applied;
          reconcileGate.complete(upload.result(scopeA));
          await tester.pumpAndSettle();
          expect(entry.state.phase, ProgressPhotoEntryPhase.saved);
          expect(find.text('Đã đối soát: ảnh đã được lưu.'), findsOneWidget);
        } finally {
          if (!pickGate.isCompleted) pickGate.complete(null);
          if (!submitGate.isCompleted) {
            submitGate.complete(upload.result(scopeA));
          }
          if (!reconcileGate.isCompleted) reconcileGate.complete(null);
          await tester.pump();
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
        }
      },
    );

    for (final sameOwner in [false, true]) {
      testWidgets(
        'same-controller rebind (${sameOwner ? 'same-owner new session' : 'A -> B'}) '
        'ignores late picker photo and keeps replacement busy pick alive',
        (tester) async {
          final pickA = Completer<ProgressPickedPhoto?>();
          final pickB = Completer<ProgressPickedPhoto?>();
          var callIdx = 0;
          picker.next = () => callIdx++ == 0 ? pickA.future : pickB.future;
          final entry = makeEntry();
          try {
            await tester.pumpWidget(_wrapSection(entry));
            await tester.pumpAndSettle();

            // Start picking on A
            await tester.tap(
              find.byKey(ProgressPhotoEntrySection.pickButtonKey),
            );
            await tester.pump();
            expect(entry.state.phase, ProgressPhotoEntryPhase.picking);

            // Rebind SAME ProgressController to B or same-owner replacement scope
            scopeACurrent = false;
            final nextScope = ProgressSessionScope(
              ownerId: sameOwner ? sdkOwner : sdkOther,
              isCurrent: () => true,
            );
            activeScope = nextScope;
            entry.refreshBinding();
            await progress.bind(nextScope);
            await tester.pumpAndSettle();

            // Replacement is unlocked (idle) and can start its own pick immediately
            expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
            await tester.tap(
              find.byKey(ProgressPhotoEntrySection.pickButtonKey),
            );
            await tester.pump();
            expect(entry.state.phase, ProgressPhotoEntryPhase.picking);

            // Late stale photo from A completes -> disposed, B stays picking (not unlocked!)
            final stalePhoto = await decodeRealPhoto(tester);
            pickA.complete(stalePhoto);
            await tester.pump();
            expect(stalePhoto.isDisposed, isTrue);
            expect(entry.state.phase, ProgressPhotoEntryPhase.picking);
            expect(
              find.byKey(ProgressPhotoEntrySection.previewCardKey),
              findsNothing,
            );

            // Replacement B completes -> B preview renders cleanly
            final freshPhoto = await decodeRealPhoto(tester);
            pickB.complete(freshPhoto);
            await tester.pumpAndSettle();
            expect(entry.state.phase, ProgressPhotoEntryPhase.preview);
            expect(
              find.byKey(ProgressPhotoEntrySection.previewImageKey),
              findsOneWidget,
            );
            expect(freshPhoto.isDisposed, isFalse);
          } finally {
            if (!pickA.isCompleted) pickA.complete(null);
            if (!pickB.isCompleted) pickB.complete(null);
            await tester.pump();
            await tester.pumpWidget(const SizedBox.shrink());
            entry.dispose();
            disposeProgressOnce();
          }
        },
      );
    }

    testWidgets(
      'late confirm and reconcile completions after newer date/busy op never '
      'show old saved banner or unlock newer busy operation',
      (tester) async {
        final submitGate = Completer<ProgressPhotoUploadResult>();
        final reconcileGate = Completer<ProgressPhotoUploadResult?>();
        final newPickGate = Completer<ProgressPickedPhoto?>();
        final entry = makeEntry();
        try {
          await tester.pumpWidget(_wrapSection(entry));
          await tester.pumpAndSettle();

          // 1. Late confirm vs newer date + newer busy pick
          await armNextPhoto(tester);
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();

          upload.onSubmit = (_) => submitGate.future;
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
          );
          await tester.pump();
          expect(
            entry.state.phase,
            ProgressPhotoEntryPhase.submitting,
            reason: 'message=${entry.state.message}',
          );

          // New form date invalidates old confirm; user starts new busy pick
          expect(entry.setDate(ProgressDate.parse('2026-12-09')), isTrue);
          await tester.pumpAndSettle();
          picker.next = () => newPickGate.future;
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pump();
          expect(entry.state.phase, ProgressPhotoEntryPhase.picking);

          // Old confirm completes applied -> MUST NOT show old saved or unlock new pick
          upload.outcome = ProgressPhotoUploadOutcome.applied;
          submitGate.complete(upload.result(scopeA));
          await tester.pump();
          expect(entry.state.phase, ProgressPhotoEntryPhase.picking);
          expect(find.text('Đã lưu ảnh riêng tư.'), findsNothing);

          newPickGate.complete(null);
          await tester.pumpAndSettle();
          expect(entry.state.phase, ProgressPhotoEntryPhase.idle);

          // 2. Late reconcile vs newer date
          upload.onLookup = (_) => reconcileGate.future;
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
          );
          await tester.pump();
          expect(entry.state.phase, ProgressPhotoEntryPhase.reconciling);

          expect(entry.setDate(ProgressDate.parse('2026-12-10')), isTrue);
          await tester.pumpAndSettle();
          reconcileGate.complete(upload.result(scopeA));
          await tester.pumpAndSettle();

          expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
          expect(entry.state.date!.value, '2026-12-10');
          expect(find.text('Đã đối soát: ảnh đã được lưu.'), findsNothing);
        } finally {
          if (!submitGate.isCompleted) {
            submitGate.complete(upload.result(scopeA));
          }
          if (!reconcileGate.isCompleted) reconcileGate.complete(null);
          if (!newPickGate.isCompleted) newPickGate.complete(null);
          await tester.pump();
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
        }
      },
    );

    testWidgets(
      'controller replacement and unmount dispose widget-owned preview clones '
      'without disposing injected controllers or services',
      (tester) async {
        final progress2 = makeProgress();
        final picker2 = EntryTestPicker();
        final upload2 = _WidgetTestUpload();
        await progress2.bind(scopeA);
        final entry1 = makeEntry();
        final entry2 = makeEntry(
          targetProgress: progress2,
          targetPicker: picker2,
          targetUpload: upload2,
        );
        try {
          await armNextPhoto(tester, picker);
          await entry1.pick();
          await armNextPhoto(tester, picker2);
          await entry2.pick();

          await tester.pumpWidget(_wrapSection(entry1));
          await tester.pumpAndSettle();
          final clone1 = tester
              .widget<RawImage>(
                find.byKey(ProgressPhotoEntrySection.previewImageKey),
              )
              .image!;
          expect(clone1.debugDisposed, isFalse);

          // Swap to entry2 -> clone1 disposed, clone2 live, entry1 still alive
          await tester.pumpWidget(_wrapSection(entry2));
          await tester.pumpAndSettle();
          expect(clone1.debugDisposed, isTrue);
          expect(entry1.isEnabled, isTrue);
          expect(entry1.state.preview!.isDisposed, isFalse);

          final clone2 = tester
              .widget<RawImage>(
                find.byKey(ProgressPhotoEntrySection.previewImageKey),
              )
              .image!;
          expect(clone2.debugDisposed, isFalse);

          // Unmount -> clone2 disposed, injected entry2/picker2/progress2 stay alive
          await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
          await tester.pumpAndSettle();
          expect(clone2.debugDisposed, isTrue);
          expect(entry2.isEnabled, isTrue);
          expect(picker2.isEnabled, isTrue);
          expect(entry2.state.preview!.isDisposed, isFalse);
          await progress2.reload();
          expect(progress2.state.snapshot, isNotNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          entry1.dispose();
          entry2.dispose();
          picker2.dispose();
          progress2.dispose();
        }
      },
    );

    testWidgets(
      'new metrics draft, phase selection, and reload revoke photo preview and '
      'dispose clone without clearing the other form or phase',
      (tester) async {
        const phaseId = '40000000-0000-0000-0000-000000000001';
        reader.phases[phaseId] = {
          'id': phaseId,
          'owner_id': sdkOwner,
          'start_date': '2026-12-01',
          'end_date': '2026-12-15',
          'name': 'Giai đoạn 1',
          'objective': 'Giảm mỡ',
          'note': '',
          'version': 1,
          'deleted': false,
        };
        await progress.reload();
        final entry = makeEntry();
        try {
          await tester.pumpWidget(_wrapSection(entry));
          await tester.pumpAndSettle();

          // 1. Metrics draft revokes photo preview without clearing metrics draft
          await armNextPhoto(tester);
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();
          final photo1 = entry.state.preview!;
          final clone1 = tester
              .widget<RawImage>(
                find.byKey(ProgressPhotoEntrySection.previewImageKey),
              )
              .image!;

          expect(
            progress.prepareMetric(
              date: ProgressDate.parse('2026-12-06'),
              operation: ProgressMetricOperation.create,
              expectedVersion: 0,
              weight: const ProgressFieldInput.set('70'),
              waist: const ProgressFieldInput.unchanged(),
            ),
            isTrue,
          );
          await tester.pumpAndSettle();

          expect(photo1.isDisposed, isTrue);
          expect(clone1.debugDisposed, isTrue);
          expect(
            find.byKey(ProgressPhotoEntrySection.previewCardKey),
            findsNothing,
          );
          // Metrics draft was NOT discarded by photo widget/controller
          expect(progress.state.preview, isNotNull);
          expect(progress.state.preview!.metric!.weight!.decimal, '70.00');
          expect(upload.submits, 0);

          // 2. Phase selection revokes photo preview without clearing phase selection
          await armNextPhoto(tester);
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();
          final photoPhase = entry.state.preview!;
          final clonePhase = tester
              .widget<RawImage>(
                find.byKey(ProgressPhotoEntrySection.previewImageKey),
              )
              .image!;

          expect(await progress.selectPhase(phaseId, 1), isTrue);
          await tester.pumpAndSettle();

          expect(photoPhase.isDisposed, isTrue);
          expect(clonePhase.debugDisposed, isTrue);
          expect(progress.state.selectedPhaseId, phaseId);
          expect(
            find.byKey(ProgressPhotoEntrySection.previewCardKey),
            findsNothing,
          );

          // 3. Reload revokes photo preview and disposes clone
          await armNextPhoto(tester);
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();
          final photo2 = entry.state.preview!;
          final clone2 = tester
              .widget<RawImage>(
                find.byKey(ProgressPhotoEntrySection.previewImageKey),
              )
              .image!;

          await progress.reload();
          await tester.pumpAndSettle();

          expect(photo2.isDisposed, isTrue);
          expect(clone2.debugDisposed, isTrue);
          expect(
            find.byKey(ProgressPhotoEntrySection.previewCardKey),
            findsNothing,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
          disposeProgressOnce();
        }
      },
    );
  });

  group('Real SDK/SQLite journal recovery and responsive layout', () {
    testWidgets(
      'unknown upload survives real SQLite reopen; rejected stays pending; '
      'reconcile recovers applied without re-picking or re-uploading',
      (tester) async {
        sqfliteFfiInit();
        final realZone = Zone.root;
        final tempDir = Directory.systemTemp.createTempSync(
          'noura-photo-entry-ui-SYNTHETIC-',
        );
        final dbPath = '${tempDir.path}/journal.db';

        Future<Database> openDb() => databaseFactoryFfiNoIsolate.openDatabase(
          dbPath,
          options: OpenDatabaseOptions(
            singleInstance: false,
            version: 1,
            onConfigure: SqliteProgressPhotoJournal.configure,
            onCreate: (db, _) => SqliteProgressPhotoJournal.createSchema(db),
          ),
        );

        final http = PhotoHttp();
        var uploads = 0;
        var lookups = 0;
        var ids = 0;
        var nextLookupOutcome = 'REJECTED';
        String? samePhotoId;
        Uint8List? observedUploadBody;
        String? observedUploadDate;
        bool? observedLookupBodyEmpty;
        String? observedLookupPhotoId;

        http.callback = (uri, headers, body, cancel) async {
          if (uri.path.endsWith('/upload')) {
            uploads++;
            observedUploadBody = Uint8List.fromList(body);
            observedUploadDate = headers['x-noura-photo-date'];
            samePhotoId = headers['x-noura-photo-id'];
          } else {
            lookups++;
            observedLookupBodyEmpty = body.isEmpty;
            observedLookupPhotoId = headers['x-noura-photo-id'];
          }
          final outcome = uri.path.endsWith('/upload')
              ? 'UNRESOLVED'
              : nextLookupOutcome;
          return ProgressMediaHttpResponse(
            status: 200,
            headers: {
              'content-type': 'application/json',
              'cache-control': 'no-store',
            },
            body: Stream.value(
              utf8.encode(
                jsonEncode({
                  'protocol': progressPhotoUploadProtocol,
                  'owner_id': sdkOwner,
                  'photo_id': headers['x-noura-photo-id'],
                  'request_id': headers['x-noura-request-id'],
                  'outcome': outcome,
                  if (outcome == 'APPLIED') 'version': 3,
                }),
              ),
            ),
          );
        };

        ProgressPhotoUploadRuntime makeRuntime() =>
            ProgressPhotoUploadRuntime.forTesting(
              backend: reader.backend,
              credentials: PhotoCredentials(),
              bearerFor: (_) => 'e30.e30.c2ln',
              http: http,
              open: openDb,
              currentScope: () => activeScope,
              newPhotoId: () {
                ids++;
                return sdkRow;
              },
            );

        var runtime = makeRuntime();
        var uploadBridge = _RealZonePhotoUpload(
          SdkProgressPhotoEntryUpload(
            runtime: runtime,
            backend: reader.backend,
          ),
          realZone,
        );
        var entry = makeEntry(targetUpload: uploadBridge);

        try {
          await tester.pumpWidget(_wrapSection(entry));
          await tester.pumpAndSettle();

          // 1. Set explicit date 2026-12-08, pick, and confirm -> UNRESOLVED staged in real SQLite
          await tester.enterText(
            find.byKey(ProgressPhotoEntrySection.dateFieldKey),
            '2026-12-08',
          );
          await tester.pumpAndSettle();
          await armNextPhoto(tester);
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();
          final original = entry.state.preview!.original;

          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
          );
          await tester.pumpAndSettle();
          final submitIo = uploadBridge.expectIo();
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
          );
          await tester.runAsync(() => submitIo);
          await tester.pumpAndSettle();

          expect(entry.state.phase, ProgressPhotoEntryPhase.pending);
          expect(original, everyElement(0));
          expect([picker.picks, ids, uploads, lookups], [1, 1, 1, 0]);
          expect(observedUploadBody, entryTestJpeg());
          expect(observedUploadDate, '2026-12-08');
          expect(
            find.byKey(ProgressPhotoEntrySection.cancelPreviewButtonKey),
            findsNothing,
          );

          // 2. Close & reopen real SQLite runtime and remount widget
          await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
          entry.dispose();
          await tester.runAsync(() => runtime.close());

          runtime = makeRuntime();
          uploadBridge = _RealZonePhotoUpload(
            SdkProgressPhotoEntryUpload(
              runtime: runtime,
              backend: reader.backend,
            ),
            realZone,
          );
          entry = makeEntry(targetUpload: uploadBridge);

          await tester.pumpWidget(_wrapSection(entry));
          await tester.pumpAndSettle();
          expect(lookups, 0);

          // 3. Explicit reconcile -> REJECTED must keep pending row in SQLite and never re-upload
          nextLookupOutcome = 'REJECTED';
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
          );
          await tester.pumpAndSettle();
          final rejectedIo = uploadBridge.expectIo();
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
          );
          await tester.runAsync(() => rejectedIo);
          await tester.pumpAndSettle();

          expect(entry.state.phase, ProgressPhotoEntryPhase.pending);
          expect([picker.picks, ids, uploads, lookups], [1, 1, 1, 1]);
          expect(observedLookupBodyEmpty, isTrue);
          expect(observedLookupPhotoId, samePhotoId);
          expect(
            find.text('Yêu cầu ảnh vẫn chờ đối soát. Không gửi lại ảnh.'),
            findsOneWidget,
          );

          final journalAfterReject = SqliteProgressPhotoJournal(open: openDb);
          try {
            final pendingRow = await tester.runAsync(
              () => journalAfterReject.load(reader.backend, sdkOwner),
            );
            expect(pendingRow, isNotNull);
            expect(pendingRow!.photoId, samePhotoId);
          } finally {
            await tester.runAsync(() => journalAfterReject.close());
          }

          // 4. Subsequent explicit reconcile -> APPLIED retires SQLite pending without second upload
          nextLookupOutcome = 'APPLIED';
          await tester.ensureVisible(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
          );
          await tester.pumpAndSettle();
          final appliedIo = uploadBridge.expectIo();
          await tester.tap(
            find.byKey(ProgressPhotoEntrySection.reconcileButtonKey),
          );
          await tester.runAsync(() => appliedIo);
          await tester.pumpAndSettle();

          expect(entry.state.phase, ProgressPhotoEntryPhase.saved);
          expect([picker.picks, ids, uploads, lookups], [1, 1, 1, 2]);
          expect(find.text('Đã đối soát: ảnh đã được lưu.'), findsOneWidget);

          final journalAfterApplied = SqliteProgressPhotoJournal(open: openDb);
          try {
            final clearedRow = await tester.runAsync(
              () => journalAfterApplied.load(reader.backend, sdkOwner),
            );
            expect(clearedRow, isNull);
          } finally {
            await tester.runAsync(() => journalAfterApplied.close());
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
          await tester.runAsync(() => runtime.close());
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      },
    );

    testWidgets(
      'renders without overflow at 320/390px and 1.8x textScale with >=48px targets and semantics',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        final entry = makeEntry();
        try {
          await armNextPhoto(tester);
          await entry.pick();

          for (final width in [320.0, 390.0]) {
            for (final textScale in [1.0, 1.8]) {
              await tester.pumpWidget(
                _wrapSection(
                  entry,
                  width: width,
                  height: 740,
                  textScale: textScale,
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);

              expect(
                find.bySemanticsLabel('Ảnh tiến trình trên thiết bị, chưa lưu'),
                findsOneWidget,
              );

              for (final key in [
                ProgressPhotoEntrySection.dateFieldKey,
                ProgressPhotoEntrySection.confirmButtonKey,
                ProgressPhotoEntrySection.cancelPreviewButtonKey,
                ProgressPhotoEntrySection.pickButtonKey,
                ProgressPhotoEntrySection.reconcileButtonKey,
              ]) {
                final finder = find.byKey(key);
                await tester.ensureVisible(finder);
                await tester.pumpAndSettle();
                final size = tester.getSize(finder);
                expect(
                  size.height,
                  greaterThanOrEqualTo(48.0),
                  reason: '$key height at $width / $textScale',
                );
                expect(
                  size.width,
                  greaterThanOrEqualTo(48.0),
                  reason: '$key width at $width / $textScale',
                );
              }
            }
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
          semanticsHandle.dispose();
        }
      },
    );
  });
}
