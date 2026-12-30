import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/progress_controller.dart';
import '../application/progress_runtime_policy.dart';
import '../application/progress_photo_deletion.dart';
import '../domain/progress.dart';
import 'progress_media_transport.dart';
import 'progress_photo_delete_gateway.dart';
import 'progress_photo_upload_gateway.dart' show ProgressPhotoUploadHttp;
import 'progress_photo_delete_http.dart';
import 'sqlite_progress_photo_delete_journal.dart';
import 'supabase_progress_gateway.dart';
import 'progress_direct_photo_gateway.dart';
import 'supabase_direct_photo_io.dart';

/// Explicit owned SDK+journal composition; not installed in app providers.
/// Constructors do no HTTP/Auth/file I/O. Production write gate stays closed.
final class ProgressPhotoDeleteRuntime {
  ProgressPhotoDeleteRuntime._(this._disposeGateway, this._journal, this._flow);
  factory ProgressPhotoDeleteRuntime.fromDirectSdk({
    ProgressRuntimePolicy policy = const ProgressRuntimePolicy.closed(),
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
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
    final journal = SqliteProgressPhotoDeleteJournal();
    return ProgressPhotoDeleteRuntime._(
      gateway.dispose,
      journal,
      ProgressPhotoDeletion(
        policy: policy,
        gateway: gateway,
        journal: journal,
        currentScope: () => source.scope,
        newCommandId: newProgressUuid,
      ),
    );
  }
  factory ProgressPhotoDeleteRuntime.fromSdk({
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
  }) {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !config.isValid ||
        config.normalizedUrl != progressMediaOrigin) {
      throw const ProgressPhotoDeleteFailure();
    }
    final gateway = HttpProgressPhotoDeleteGateway.fromSdk(
      config: config,
      client: client,
      source: source,
      http: createProgressPhotoDeleteHttp(),
    );
    final journal = SqliteProgressPhotoDeleteJournal();
    final flow = ProgressPhotoDeletion(
      gateway: gateway,
      journal: journal,
      currentScope: () => source.scope,
      newCommandId: newProgressUuid,
    );
    return ProgressPhotoDeleteRuntime._(gateway.dispose, journal, flow);
  }
  factory ProgressPhotoDeleteRuntime.forTesting({
    required String backend,
    required ProgressMediaCredentials credentials,
    required String Function(ProgressMediaLease) bearerFor,
    required ProgressPhotoUploadHttp http,
    required Future<Database> Function() open,
    required ProgressSessionScope? Function() currentScope,
    required String Function() newCommandId,
  }) {
    final gateway = HttpProgressPhotoDeleteGateway.forTesting(
      backend: backend,
      credentials: credentials,
      bearerFor: bearerFor,
      http: http,
    );
    final journal = SqliteProgressPhotoDeleteJournal(open: open);
    final flow = ProgressPhotoDeletion.forTesting(
      gateway: gateway,
      journal: journal,
      currentScope: currentScope,
      newCommandId: newCommandId,
    );
    return ProgressPhotoDeleteRuntime._(gateway.dispose, journal, flow);
  }
  final void Function() _disposeGateway;
  final SqliteProgressPhotoDeleteJournal _journal;
  final ProgressPhotoDeletion _flow;
  final _active = <Future<void>>{};
  Future<void>? _closing;
  bool get isEnabled => _closing == null && _flow.isEnabled;
  Future<T> _track<T>(Future<T> Function() work) {
    if (_closing != null) {
      return Future.error(const ProgressPhotoDeleteFailure());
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

  Future<ProgressPhotoDeleteResult> submitConfirmed(
    ProgressSessionScope scope, {
    required bool userConfirmed,
    required ProgressPhoto photo,
  }) => _track(
    () => _flow.submitConfirmed(
      scope,
      userConfirmed: userConfirmed,
      photo: photo,
    ),
  );

  Future<ProgressPhotoDeleteResult?> reconcile(
    ProgressSessionScope scope, {
    required bool userConfirmed,
  }) => _track(() => _flow.reconcile(scope, userConfirmed: userConfirmed));

  Future<ProgressPhotoDeleteIntent?> pendingIntent(
    ProgressSessionScope scope,
  ) => _track(() => _flow.pendingIntent(scope));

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
  String toString() => 'ProgressPhotoDeleteRuntime(redacted)';
}
