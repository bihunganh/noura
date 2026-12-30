import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_entry_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/domain/progress.dart';

import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_native_photo_picker_test.dart' show entryTestSelection;
import 'progress_photo_entry_controller_test.dart'
    show EntryTestPicker, EntryTestUpload;
import 'progress_sdk_fixtures.dart';

// Timer and injected UTC time are fake, but the controller also checks a
// real Stopwatch. Avoid making submit depend on a 10 ms host scheduling slot.
const previewLifetime = Duration(seconds: 30);
final pastDeadline = previewLifetime + const Duration(milliseconds: 1);

void main() {
  for (final outcome in ProgressPhotoUploadOutcome.values) {
    testWidgets(
      'confirmed $outcome reply after preview deadline retains result',
      (tester) async {
        final selected = (await tester.runAsync(entryTestSelection))!;
        final f = await DeadlineFixture.create();
        final entered = Completer<void>(),
            reply = Completer<ProgressPhotoUploadResult>();
        f.picker.next = () async => selected;
        f.upload.outcome = outcome;
        f.upload.onSubmit = (scope) {
          entered.complete();
          return reply.future;
        };
        try {
          await f.entry.pick();
          final sent = f.entry.confirm(userConfirmed: true);
          // A rejected confirmation completes without calling submit.
          await Future.any<void>([entered.future, sent]);
          expect(
            entered.isCompleted,
            isTrue,
            reason: 'confirm did not reach submit',
          );
          f.now = f.now.add(pastDeadline);
          await tester.pump(pastDeadline);
          expect(f.entry.state.phase, ProgressPhotoEntryPhase.submitting);
          expect(f.entry.canPick, isFalse);
          reply.complete(f.upload.result(f.current));
          await sent;
          expect(
            f.entry.state.phase,
            outcome == ProgressPhotoUploadOutcome.applied
                ? ProgressPhotoEntryPhase.saved
                : ProgressPhotoEntryPhase.pending,
          );
          expect(f.upload.submits, 1);
          expect(f.entry.state.message, isNot(contains('chọn ảnh lại')));
          await f.entry.confirm(userConfirmed: true);
          expect(f.upload.submits, 1);
          if (outcome != ProgressPhotoUploadOutcome.applied) {
            await f.entry.pick();
            expect(f.picker.picks, 1);
            f.upload.outcome = ProgressPhotoUploadOutcome.applied;
            await f.entry.reconcile(userConfirmed: true);
            expect(f.entry.state.phase, ProgressPhotoEntryPhase.saved);
            expect([f.upload.submits, f.upload.lookups], [1, 1]);
          }
        } finally {
          if (!reply.isCompleted) reply.complete(f.upload.result(f.current));
          f.dispose();
        }
      },
    );
  }
  for (final sameOwner in [false, true]) {
    testWidgets(
      'new session after send rejects stale result; sameOwner=$sameOwner',
      (tester) async {
        final selected = (await tester.runAsync(entryTestSelection))!;
        final f = await DeadlineFixture.create();
        final entered = Completer<void>(),
            reply = Completer<ProgressPhotoUploadResult>();
        final oldScope = f.current;
        f.picker.next = () async => selected;
        f.upload.onSubmit = (scope) {
          entered.complete();
          return reply.future;
        };
        try {
          await f.entry.pick();
          final sent = f.entry.confirm(userConfirmed: true);
          // A rejected confirmation completes without calling submit.
          await Future.any<void>([entered.future, sent]);
          expect(
            entered.isCompleted,
            isTrue,
            reason: 'confirm did not reach submit',
          );
          f.current = ProgressSessionScope(
            ownerId: sameOwner ? sdkOwner : sdkOther,
            isCurrent: () => true,
          );
          f.entry.refreshBinding();
          await f.progress.bind(f.current);
          final replacement = f.entry.state;
          f.now = f.now.add(pastDeadline);
          await tester.pump(pastDeadline);
          reply.complete(f.upload.result(oldScope));
          await sent;
          expect(identical(f.entry.state, replacement), isTrue);
          expect(f.entry.state.phase, ProgressPhotoEntryPhase.idle);
          expect(f.entry.state.preview, isNull);
          expect(f.upload.submits, 1);
        } finally {
          if (!reply.isCompleted) reply.complete(f.upload.result(oldScope));
          f.dispose();
        }
      },
    );
  }
  testWidgets('preview expires before confirm: no SDK handoff', (tester) async {
    final selected = (await tester.runAsync(entryTestSelection))!;
    final f = await DeadlineFixture.create();
    f.picker.next = () async => selected;
    try {
      await f.entry.pick();
      f.now = f.now.add(pastDeadline);
      await tester.pump(pastDeadline);
      expect(f.entry.canConfirm, isFalse);
      await f.entry.confirm(userConfirmed: true);
      expect(f.upload.submits, 0);
      expect(selected.isDisposed, isTrue);
    } finally {
      f.dispose();
    }
  });
}

class DeadlineFixture {
  final reader = ProductGateway();
  final picker = EntryTestPicker();
  final upload = EntryTestUpload();
  late DateTime now = reader.now;
  ProgressSessionScope current = ProgressSessionScope(
    ownerId: sdkOwner,
    isCurrent: () => true,
  );
  late ProgressController progress;
  late ProgressPhotoEntryController entry;
  static Future<DeadlineFixture> create() async {
    final f = DeadlineFixture();
    f.progress = ProgressController(
      gateway: f.reader,
      initialRange: ProgressRange(
        ProgressDate.parse('2026-12-01'),
        ProgressDate.parse('2026-12-31'),
      ),
      idFactory: () => sdkRow,
      clock: () => f.now,
    );
    await f.progress.bind(f.current);
    f.entry = ProgressPhotoEntryController.forTesting(
      progress: f.progress,
      picker: f.picker,
      upload: f.upload,
      currentScope: () => f.current,
      clock: () => f.now,
      calendarFor: (s) async => ProgressCalendar(
        scope: s,
        today: ProgressDate.parse('2026-12-06'),
        timezone: 'UTC',
        preferenceVersion: 1,
        observedAtUtc: f.now,
        expiresAtUtc: f.now.add(previewLifetime),
      ),
    );
    return f;
  }

  void dispose() {
    entry.dispose();
    picker.dispose();
    progress.dispose();
  }
}
