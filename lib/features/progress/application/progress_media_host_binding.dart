import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_models.dart';
import '../domain/progress.dart';
import 'progress_controller.dart';
import 'progress_host_binding.dart';
import 'progress_private_media_controller.dart';

/// Provenance of an actual validated read, not an owner-ID equality shortcut.
/// Weak keys do not retain an old account's snapshots.
final class ProgressMediaSnapshotBindings {
  final _scopes = Expando<ProgressSessionScope>();

  bool matches(ProgressSnapshot snapshot, ProgressSessionScope scope) =>
      identical(_scopes[snapshot], scope);

  ProgressReadGateway track(ProgressReadGateway delegate) =>
      _TrackingGateway(delegate, this);
}

final class _TrackingGateway implements ProgressReadGateway {
  _TrackingGateway(this.delegate, this.bindings);
  final ProgressReadGateway delegate;
  final ProgressMediaSnapshotBindings bindings;

  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) async {
    final result = await delegate.read(scope, range);
    if (!scope.isCurrent() ||
        !identical(result.scope, scope) ||
        result.snapshot.ownerId != scope.ownerId ||
        result.snapshot.range.key != range.key ||
        (result.calendar != null &&
            !identical(result.calendar!.scope, scope))) {
      throw const ProgressMediaFailure();
    }
    bindings._scopes[result.snapshot] = scope;
    return result;
  }
}

/// Owns listeners only. Clears images synchronously on loading/session/profile
/// changes; never issues a read or derives a scope from a profile alone.
final class ProgressMediaHostBinding extends ChangeNotifier {
  ProgressMediaHostBinding({
    required this.progress,
    required this.media,
    required this.auth,
    required this.bindings,
    this.source,
  }) {
    progress.addListener(_changed);
    auth.addListener(_changed);
    source?.addListener(_changed);
    _changed();
  }
  final ProgressController progress;
  final ProgressPrivateMediaController media;
  final ValueListenable<AuthSessionState> auth;
  final ProgressMediaSnapshotBindings bindings;
  final ProgressHostSessionSource? source;
  ProgressSnapshot? _snapshot;
  ProgressSessionScope? _scope;
  bool _disposed = false;
  bool _initialized = false;
  ProgressViewPhase get phase => progress.state.phase;

  void _changed() {
    if (_disposed) return;
    ProgressSnapshot? snapshot;
    ProgressSessionScope? scope;
    try {
      final profile = auth.value;
      final state = progress.state;
      final candidate = source?.scope;
      final value = state.snapshot;
      if (profile.status == AuthStatus.signedInComplete &&
          candidate != null &&
          candidate.ownerId == profile.userId &&
          candidate.isCurrent() &&
          value != null &&
          value.ownerId == candidate.ownerId &&
          (state.phase == ProgressViewPhase.ready ||
              state.phase == ProgressViewPhase.empty) &&
          bindings.matches(value, candidate)) {
        snapshot = value;
        scope = candidate;
      }
    } catch (_) {
      // A failing lifecycle source is a lock, never a fixture fallback.
    }
    if (!_initialized ||
        !identical(snapshot, _snapshot) ||
        !identical(scope, _scope)) {
      _initialized = true;
      _snapshot = snapshot;
      _scope = scope;
      media.bind(scope, snapshot);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    progress.removeListener(_changed);
    auth.removeListener(_changed);
    source?.removeListener(_changed);
    _snapshot = null;
    _scope = null;
    media.bind(null, null);
    super.dispose();
  }
}
