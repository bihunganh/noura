import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/progress_controller.dart';
import '../application/progress_runtime_policy.dart';
import '../application/progress_photo_submission.dart';
import '../domain/progress.dart';
import 'progress_media_transport.dart';
import 'progress_photo_upload_gateway.dart';
import 'progress_photo_upload_http.dart';
import 'sqlite_progress_photo_journal.dart';
import 'supabase_progress_gateway.dart';
import 'progress_direct_photo_gateway.dart';
import 'supabase_direct_photo_io.dart';

/// Explicit owned SDK+journal composition; not installed in app providers.
/// Constructors do no HTTP/Auth/file I/O. Production write gate stays closed.
final class ProgressPhotoUploadRuntime {
  ProgressPhotoUploadRuntime._(this._disposeGateway, this._journal, this._flow);
  factory ProgressPhotoUploadRuntime.fromDirectSdk({
    ProgressRuntimePolicy policy = const ProgressRuntimePolicy.closed(),
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
    Future<bool> Function(ProgressSessionScope)? noPendingDelete,
  }) {
    final gateway = ProgressDirectPhotoGateway(
      policy: policy,
      backend: config.normalizedUrl,
      io: SupabaseDirectPhotoIo(
        policy: policy,
        config: config,
        client: client,
        source: source,
      ),
      currentScope: () => source.scope,
    );
    final journal = SqliteProgressPhotoJournal();
    return ProgressPhotoUploadRuntime._(
      gateway.dispose,
      journal,
      ProgressPhotoSubmission(
        policy: policy,
        gateway: gateway,
        journal: journal,
        currentScope: () => source.scope,
        newPhotoId: newProgressUuid,
        noPendingDelete: noPendingDelete,
      ),
    );
  }
  factory ProgressPhotoUploadRuntime.fromSdk({
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
  }) {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !config.isValid ||
        config.normalizedUrl != progressMediaOrigin) {
      throw const ProgressPhotoSubmissionFailure();
    }
    final gateway = HttpProgressPhotoUploadGateway.fromSdk(
      config: config,
      client: client,
      source: source,
      http: createProgressPhotoUploadHttp(),
    );
    final journal = SqliteProgressPhotoJournal();
    final flow = ProgressPhotoSubmission(
      gateway: gateway,
      journal: journal,
      currentScope: () => source.scope,
      newPhotoId: newProgressUuid,
    );
    return ProgressPhotoUploadRuntime._(gateway.dispose, journal, flow);
  }
  factory ProgressPhotoUploadRuntime.forTesting({
    required String backend,
    required ProgressMediaCredentials credentials,
    required String Function(ProgressMediaLease) bearerFor,
    required ProgressPhotoUploadHttp http,
    required Future<Database> Function() open,
    required ProgressSessionScope? Function() currentScope,
    required String Function() newPhotoId,
  }) {
    final gateway = HttpProgressPhotoUploadGateway.forTesting(
      backend: backend,
      credentials: credentials,
      bearerFor: bearerFor,
      http: http,
    );
    final journal = SqliteProgressPhotoJournal(open: open);
    final flow = ProgressPhotoSubmission.forTesting(
      gateway: gateway,
      journal: journal,
      currentScope: currentScope,
      newPhotoId: newPhotoId,
    );
    return ProgressPhotoUploadRuntime._(gateway.dispose, journal, flow);
  }
  final void Function() _disposeGateway;
  final SqliteProgressPhotoJournal _journal;
  final ProgressPhotoSubmission _flow;
  final _active = <Future<void>>{};
  Future<void>? _closing;
  bool get isEnabled => _closing == null && _flow.isEnabled;
  Future<T> _track<T>(Future<T> Function() work) {
    if (_closing != null) {
      return Future.error(const ProgressPhotoSubmissionFailure());
    }
    final future = work();
    final settled = future.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _active.add(settled);
    settled.whenComplete(() => _active.remove(settled));
    return future;
  }

  Future<ProgressPhotoUploadResult> submitConfirmed(
    ProgressSessionScope scope, {
    required bool userConfirmed,
    required ProgressDate date,
    required String timezone,
    required int preferenceVersion,
    required Uint8List original,
  }) => _track(
    () => _flow.submitConfirmed(
      scope,
      userConfirmed: userConfirmed,
      date: date,
      timezone: timezone,
      preferenceVersion: preferenceVersion,
      original: original,
    ),
  );
  Future<ProgressPhotoUploadResult> continueFirstUpload(
    ProgressPhotoReservation proof, {
    required Uint8List jpeg,
    required bool userConfirmed,
    required bool Function() isCurrent,
    required Future<ProgressCalendar?> Function() readCalendar,
  }) => _track(
    () => _flow.continueFirstUpload(
      proof,
      jpeg: jpeg,
      userConfirmed: userConfirmed,
      isCurrent: isCurrent,
      readCalendar: readCalendar,
    ),
  );

  Future<ProgressPhotoUploadResult?> reconcile(
    ProgressSessionScope scope, {
    required bool userConfirmed,
  }) => _track(() => _flow.reconcile(scope, userConfirmed: userConfirmed));

  /// Invalidate -> cancel network -> settle owned operations -> close SQLite.
  /// Never closes the caller's SDK/source, and never deletes pending metadata.
  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    _flow.dispose();
    _disposeGateway();
    while (_active.isNotEmpty) {
      await Future.wait(_active.toList());
    }
    await _journal.close();
  }

  @override
  String toString() => 'ProgressPhotoUploadRuntime(redacted)';
}
