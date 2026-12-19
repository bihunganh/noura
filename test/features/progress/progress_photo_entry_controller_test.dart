import 'dart:async';

import 'package:crypto/crypto.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_entry_controller.dart';
import 'package:noura/features/progress/application/progress_photo_entry_providers.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/progress_native_photo_picker.dart';
import 'package:noura/features/progress/domain/progress.dart';

import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_native_photo_picker_test.dart'
    show entryTestSelection, entryTestJpeg;
import 'progress_sdk_fixtures.dart';

class EntryTestPicker implements ProgressPhotoPicker {
  @override
  bool isEnabled = true;
  int picks = 0, cancels = 0;
  Future<ProgressPickedPhoto?> Function()? next;
  @override
  Future<ProgressPickedPhoto?> pick(ProgressSessionScope scope) async {
    picks++;
    return next == null ? await entryTestSelection() : await next!();
  }

  @override
  void cancelPending() {
    cancels++;
  }

  @override
  void dispose() {
    isEnabled = false;
  }
}

class EntryTestUpload implements ProgressPhotoEntryUpload {
  @override
  String get backend => 'http://127.0.0.1:8137';
  @override
  bool isEnabled = true;
  int submits = 0, lookups = 0;
  Future<ProgressPhotoUploadResult> Function(ProgressSessionScope)? onSubmit;
  Future<ProgressPhotoUploadResult?> Function(ProgressSessionScope)? onLookup;
  ProgressPhotoUploadOutcome outcome = ProgressPhotoUploadOutcome.applied;
  ProgressDate? submittedDate;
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
    expect(original, isNotEmpty);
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

class _FirstUpload extends EntryTestUpload
    implements ProgressPhotoFirstUploadPort {
  int continuations = 0;
  bool wrong = false;
  @override
  Future<ProgressPhotoUploadResult?> reconcile(
    ProgressSessionScope scope,
  ) async {
    lookups++;
    final jpeg = entryTestJpeg();
    if (wrong) jpeg[20] ^= 1;
    final intent = ProgressPhotoIntent(
      backend: backend,
      ownerId: scope.ownerId,
      photoId: sdkRow,
      date: ProgressDate.parse('2026-12-05'),
      timezone: 'UTC',
      preferenceVersion: 1,
    );
    return ProgressPhotoUploadResult(
      backend: backend,
      ownerId: scope.ownerId,
      photoId: sdkRow,
      outcome: ProgressPhotoUploadOutcome.unresolved,
      reservation: ProgressPhotoReservation(
        scope,
        intent,
        sha256.convert(jpeg).toString(),
        jpeg.length,
      ),
    );
  }

  @override
  Future<ProgressPhotoUploadResult> continueFirstUpload(
    ProgressPhotoReservation proof, {
    required Uint8List jpeg,
    required bool userConfirmed,
    required bool Function() isCurrent,
    required Future<ProgressCalendar?> Function() readCalendar,
  }) async {
    expect(userConfirmed, isTrue);
    expect(proof.matches(jpeg), isTrue);
    expect(proof.matchesCalendar((await readCalendar())!), isTrue);
    expect(isCurrent(), isTrue);
    continuations++;
    return result(proof.scope);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProductGateway reader;
  late ProgressController progress;
  late EntryTestPicker picker;
  late EntryTestUpload upload;
  late ProgressPhotoEntryController entry;
  late ProgressSessionScope scope;
  ProgressSessionScope? current;
  var contexts = 0;
  Future<ProgressCalendar?> Function(ProgressSessionScope)? calendarOverride;
  ProgressPhotoEntryController make({bool production = false}) => production
      ? ProgressPhotoEntryController(
          progress: progress,
          picker: picker,
          upload: upload,
          currentScope: () => current,
          calendarFor: (s) async {
            contexts++;
            return reader.calendar(s);
          },
          clock: () => reader.now,
        )
      : ProgressPhotoEntryController.forTesting(
          progress: progress,
          picker: picker,
          upload: upload,
          currentScope: () => current,
          calendarFor: (s) async {
            contexts++;
            return calendarOverride == null
                ? reader.calendar(s)
                : await calendarOverride!(s);
          },
          clock: () => reader.now,
        );
  setUp(() async {
    reader = ProductGateway();
    scope = ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => true);
    current = scope;
    picker = EntryTestPicker();
    upload = EntryTestUpload();
    contexts = 0;
    calendarOverride = null;
    progress = ProgressController(
      gateway: reader,
      initialRange: ProgressRange(
        ProgressDate.parse('2026-12-01'),
        ProgressDate.parse('2026-12-31'),
      ),
      idFactory: () => sdkRow,
      clock: () => reader.now,
    );
    await progress.bind(scope);
    entry = make();
  });
  tearDown(() {
    entry.dispose();
    picker.dispose();
    progress.dispose();
  });
  test(
    'only explicit check + matching re-pick + confirm continues the same reservation',
    () async {
      entry.dispose();
      final port = _FirstUpload();
      upload = port;
      entry = make();
      await entry.reconcile(userConfirmed: false);
      expect(entry.state.firstUpload, isFalse);
      expect(port.lookups, 0);
      port.wrong = true;
      await entry.reconcile(userConfirmed: true);
      expect(entry.state.firstUpload, isTrue);
      expect(entry.state.date!.value, '2026-12-05');
      expect(entry.setDate(ProgressDate.parse('2026-12-06')), isFalse);
      await entry.pick();
      expect(entry.canConfirm, isFalse);
      expect(entry.state.preview, isNull);
      expect(entry.state.message, contains('không khớp'));
      expect(port.continuations, 0);
      port.wrong = false;
      await entry.reconcile(userConfirmed: true);
      await entry.pick();
      expect(entry.canConfirm, isTrue);
      expect(entry.state.firstUpload, isTrue);
      await entry.confirm(userConfirmed: false);
      expect(port.continuations, 0);
      await entry.confirm(userConfirmed: true);
      expect(port.continuations, 1);
      expect(port.submits, 0);
      expect(entry.state.phase, ProgressPhotoEntryPhase.saved);
      expect(entry.state.firstUpload, isFalse);
    },
  );

  test(
    'production gate/provider closes before context/native/SDK/journal',
    () async {
      entry.dispose();
      entry = make(production: true);
      await entry.pick();
      await entry.confirm(userConfirmed: true);
      await entry.reconcile(userConfirmed: true);
      expect(
        [contexts, picker.picks, upload.submits, upload.lookups],
        [0, 0, 0, 0],
      );
      expect(entry.state.phase, ProgressPhotoEntryPhase.locked);
      final container = ProviderContainer();
      try {
        expect(container.read(progressPhotoUploadRuntimeProvider), isNull);
        expect(
          container.read(progressPhotoEntryControllerProvider).canPick,
          isFalse,
        );
      } finally {
        container.dispose();
      }
    },
  );
  test(
    'construct/rebuild has no side effect; explicit pick previews only, cancel frees RAM',
    () async {
      expect([contexts, picker.picks, upload.submits], [0, 0, 0]);
      await entry.pick();
      expect(entry.state.phase, ProgressPhotoEntryPhase.preview);
      expect(entry.state.date!.value, '2026-12-06');
      expect(upload.submits, 0);
      final selected = entry.state.preview!, bytes = selected.original;
      entry.cancelPreview();
      expect(bytes, everyElement(0));
      expect(entry.state.preview, isNull);
      expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
    },
  );
  test(
    'only explicit true confirm dispatches once with exact chosen date',
    () async {
      entry.setDate(ProgressDate.parse('2026-12-08'));
      await entry.pick();
      await entry.confirm(userConfirmed: false);
      expect(upload.submits, 0);
      await entry.confirm(userConfirmed: true);
      expect(upload.submits, 1);
      expect(upload.submittedDate!.value, '2026-12-08');
      expect(entry.state.phase, ProgressPhotoEntryPhase.saved);
      await entry.confirm(userConfirmed: true);
      expect(upload.submits, 1);
      entry.setDate(ProgressDate.parse('2026-12-09'));
      expect(entry.state.message, isNull);
      expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
    },
  );
  test(
    'picker cancel/error never dispatches or creates a journal intent',
    () async {
      picker.next = () async => null;
      await entry.pick();
      expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
      picker.next = () async =>
          throw StateError('SYNTHETIC_PRIVATE_PROVIDER_DETAIL');
      await entry.pick();
      expect(entry.state.phase, ProgressPhotoEntryPhase.failed);
      expect(entry.state.message, isNot(contains('PRIVATE_PROVIDER_DETAIL')));
      expect(upload.submits, 0);
    },
  );
  test(
    'new date revokes preview and clears success, no implicit replacement request',
    () async {
      await entry.pick();
      final selected = entry.state.preview!;
      entry.setDate(ProgressDate.parse('2026-12-07'));
      expect(selected.isDisposed, isTrue);
      expect(entry.state.preview, isNull);
      expect(entry.canConfirm, isFalse);
      expect([picker.picks, upload.submits], [1, 0]);
    },
  );
  test(
    'changed calendar preference at confirm invalidates before SDK call',
    () async {
      await entry.pick();
      calendarOverride = (s) async => ProgressCalendar(
        scope: s,
        today: reader.calendar(s).today,
        timezone: 'Asia/Singapore',
        preferenceVersion: 2,
        observedAtUtc: reader.now,
        expiresAtUtc: reader.now.add(const Duration(minutes: 1)),
      );
      await entry.confirm(userConfirmed: true);
      expect(upload.submits, 0);
      expect(entry.state.phase, ProgressPhotoEntryPhase.failed);
    },
  );
  test('future calendar/foreign scope rejects before opening picker', () async {
    calendarOverride = (s) async => ProgressCalendar(
      scope: s,
      today: reader.calendar(s).today,
      timezone: 'UTC',
      preferenceVersion: 1,
      observedAtUtc: reader.now.add(const Duration(seconds: 1)),
      expiresAtUtc: reader.now.add(const Duration(minutes: 1)),
    );
    await entry.pick();
    expect(picker.picks, 0);
    expect(entry.state.phase, ProgressPhotoEntryPhase.failed);
  });
  for (final owner in [sdkOwner, sdkOther]) {
    test(
      'same/new owner scope replacement drops late selected photo ($owner)',
      () async {
        final pending = Completer<ProgressPickedPhoto?>(),
            entered = Completer<void>();
        picker.next = () {
          entered.complete();
          return pending.future;
        };
        final first = entry.pick();
        await entered.future;
        final next = ProgressSessionScope(
          ownerId: owner,
          isCurrent: () => true,
        );
        current = next;
        entry.refreshBinding();
        await progress.bind(next);
        final stale = await entryTestSelection();
        pending.complete(stale);
        await first;
        expect(stale.isDisposed, isTrue);
        expect(entry.state.preview, isNull);
        expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
        expect(upload.submits, 0);
      },
    );
  }
  test('late old picker cannot clear replacement picking operation', () async {
    final a = Completer<ProgressPickedPhoto?>(),
        b = Completer<ProgressPickedPhoto?>(),
        enteredA = Completer<void>(),
        enteredB = Completer<void>();
    var picks = 0;
    picker.next = () {
      if (picks++ == 0) {
        enteredA.complete();
        return a.future;
      }
      enteredB.complete();
      return b.future;
    };
    final old = entry.pick();
    await enteredA.future;
    final replacement = ProgressSessionScope(
      ownerId: sdkOwner,
      isCurrent: () => true,
    );
    current = replacement;
    entry.refreshBinding();
    await progress.bind(replacement);
    final fresh = entry.pick();
    await enteredB.future;
    final stale = await entryTestSelection();
    a.complete(stale);
    await old;
    expect(entry.state.phase, ProgressPhotoEntryPhase.picking);
    b.complete(await entryTestSelection());
    await fresh;
    expect(entry.state.phase, ProgressPhotoEntryPhase.preview);
  });
  test(
    'form date change while applied reply pending prevents old saved banner',
    () async {
      await entry.pick();
      final pending = Completer<ProgressPhotoUploadResult>(),
          entered = Completer<void>();
      upload.onSubmit = (s) {
        entered.complete();
        return pending.future;
      };
      final old = entry.confirm(userConfirmed: true);
      await entered.future;
      entry.setDate(ProgressDate.parse('2026-12-09'));
      pending.complete(upload.result(scope));
      await old;
      expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
      expect(entry.state.message, isNull);
      expect(entry.state.date!.value, '2026-12-09');
    },
  );
  test(
    'unresolved keeps pending; explicit recovery never re-picks/re-submits',
    () async {
      upload.outcome = ProgressPhotoUploadOutcome.unresolved;
      await entry.pick();
      await entry.confirm(userConfirmed: true);
      expect(entry.state.phase, ProgressPhotoEntryPhase.pending);
      expect(entry.canPick, isFalse);
      await entry.reconcile(userConfirmed: false);
      expect(upload.lookups, 0);
      upload.outcome = ProgressPhotoUploadOutcome.applied;
      await entry.reconcile(userConfirmed: true);
      expect([picker.picks, upload.submits, upload.lookups], [1, 1, 1]);
      expect(entry.state.phase, ProgressPhotoEntryPhase.saved);
    },
  );
  test(
    'reload/disposal revokes owned preview and listeners without owning Progress',
    () async {
      await entry.pick();
      final selected = entry.state.preview!;
      await progress.reload();
      expect(selected.isDisposed, isTrue);
      expect(entry.state.preview, isNull);
      entry.dispose();
      await progress.reload();
      expect(progress.state.snapshot, isNotNull);
    },
  );
  test(
    'new metrics draft revokes pending photo preview without discarding the metrics draft',
    () async {
      await entry.pick();
      final selected = entry.state.preview!;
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
      expect(selected.isDisposed, isTrue);
      expect(progress.state.preview, isNotNull);
      expect(entry.state.preview, isNull);
      expect(upload.submits, 0);
    },
  );
  test(
    'old recovery success cannot describe a newly selected date as saved',
    () async {
      final pending = Completer<ProgressPhotoUploadResult?>(),
          entered = Completer<void>();
      upload.onLookup = (scope) {
        entered.complete();
        return pending.future;
      };
      final old = entry.reconcile(userConfirmed: true);
      await entered.future;
      entry.setDate(ProgressDate.parse('2026-12-09'));
      pending.complete(upload.result(scope));
      await old;
      expect(entry.state.phase, ProgressPhotoEntryPhase.idle);
      expect(entry.state.message, isNull);
      expect(entry.state.date!.value, '2026-12-09');
    },
  );
  test(
    'expired local calendar prevents confirm without changing host clock or TTL',
    () async {
      entry.dispose();
      var now = reader.now;
      entry = ProgressPhotoEntryController.forTesting(
        progress: progress,
        picker: picker,
        upload: upload,
        currentScope: () => current,
        calendarFor: (s) async => reader.calendar(s),
        clock: () => now,
      );
      await entry.pick();
      now = now.add(const Duration(minutes: 2));
      expect(entry.canConfirm, isFalse);
      await entry.confirm(userConfirmed: true);
      expect(upload.submits, 0);
    },
  );
}
